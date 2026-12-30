// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Native bibliography label equations")
struct CSLLabelEquationTests {
    func math(_ body: String = #"\frac{a}{b}"#, kind: AdocMathKind = .latex) -> AdocInline {
        .math(kind:kind,body:body,display:false,span:nil)
    }
    func render(_ label: [AdocInline]) throws -> (PageLayout,Data) {
        let result = try NativePDFRenderer().render(CSLRichLabelTests().rawDocument(label))
        return (try JSONDecoder().decode(PageLayout.self,from:result.layoutJSON),result.data)
    }
    @Test(arguments:[(#"\frac{a}{b}"#,AdocMathKind.latex),("sqrt(x)",.asciimath)])
    func equationsUseTypesetWidthAndInkBounds(_ example: (String,AdocMathKind)) throws {
        let (layout,pdf) = try render([math(example.0,kind:example.1)])
        let line = try #require(layout.lines.first { $0.kind == .bibliography && $0.marker != nil })
        let marker = try #require(line.marker), equation = try #require(layout.equations.first)
        #expect(layout.equations.count == 1)
        #expect(abs(marker.width-equation.box.width) < 0.001)
        #expect(abs(marker.x-equation.x) < 0.001)
        #expect(equation.baseline-equation.box.ascent >= line.top-0.001)
        #expect(equation.baseline+equation.box.descent <= line.top+line.leading+0.001)
        #expect(!equation.box.glyphs.isEmpty)
        #expect(String(decoding:pdf,as:UTF8.self).contains("Math"))
    }
    @Test(arguments:[false,true])
    func linkedEquationsHaveBoxAnnotationsAndUnderlinesBelowTheDenominator(_ explicit: Bool) throws {
        let children: [AdocInline] = explicit ? [.styled([math()],style:.init(underline:.on),span:nil)] : [math()]
        let (layout,_) = try render([.link(target:"https://example.com",text:children,span:nil)])
        let line = try #require(layout.lines.first { $0.marker != nil })
        let run = try #require(line.marker?.runs?.first), equation = try #require(layout.equations.first)
        let link = try #require(layout.links.first { $0.target.kind == .uri })
        #expect(abs(link.x-equation.x) < 0.001 && abs(link.width-equation.box.width) < 0.001)
        #expect(abs(link.top-(equation.baseline-equation.box.ascent)) < 0.001)
        #expect(abs(link.height-equation.box.ascent-equation.box.descent) < 0.001)
        let fonts = try FontCatalog()
        let rule = fonts.underline(run,size:line.size) ?? fonts.linkUnderline(run,size:line.size)
        #expect(rule.offset > equation.box.descent)
        #expect(equation.baseline+rule.offset+rule.thickness/2 <= line.top+line.leading+0.001)
    }
    @Test func scriptEquationsRetainTheirScaledBoxesAndShiftedBaselines() throws {
        let (layout,_) = try render([.text("Eq ",span:nil),.superscript([math()],span:nil)])
        let line = try #require(layout.lines.first { $0.marker != nil })
        let runs = try #require(line.marker?.runs), run = try #require(runs.last)
        let equation = try #require(layout.equations.first), fonts = try FontCatalog()
        #expect(run.script == .superscript)
        #expect(equation.baseline < line.baseline)
        #expect(abs(equation.baseline-run.baseline(line.baseline,size:line.size)) < 0.001)
        #expect(equation.box.width < fonts.equation(try #require(run.equation),size:line.size).width)
        #expect(equation.x > (line.marker?.x ?? equation.x))
    }
    @Test func structuredPartsKeepOneEquationMarkerEachAcrossPages() throws {
        var document = try CSLRichLabelTests().rawDocument([math()])
        let index = try #require(document.blocks.firstIndex { if case .list = $0 { true } else { false } })
        guard case .list(var list) = document.blocks[index] else { throw CSLError("Expected bibliography") }
        let body: [AdocInline] = [.text(Array(repeating:"A long bibliography body",count:100).joined(separator:" "),span:nil)]
        list.items[0].bibliography = .init(label:[],citation:[],parts:[.init(label:[math()],body:body),.init(label:[math(#"\sqrt{x}"#)],body:body)],alignment:.margin)
        document.blocks[index] = .list(list)
        let result = try NativePDFRenderer(options:.init(pageGeometry:.init(width:440,height:260,left:150,right:30,top:30,bottom:30))).render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:result.layoutJSON)
        #expect(layout.pageCount > 1)
        #expect(layout.lines.filter { $0.marker != nil }.count == 2)
        #expect(layout.equations.count == 2)
    }
    @Test func displayMalformedAndOverwideEquationsStillFail() throws {
        let labels: [[AdocInline]] = [[.math(kind:.latex,body:"x",display:true,span:nil)],[math(#"\unknown{x}"#)],[math(Array(repeating:"x",count:500).joined(separator:"+"))]]
        for label in labels { #expect(throws:NativePDFError.self) { try render(label) } }
    }
}
