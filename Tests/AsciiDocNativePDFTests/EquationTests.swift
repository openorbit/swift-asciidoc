import Foundation
import AsciiDocCore
import Testing
import CHarfBuzzTestSupport
@testable import AsciiDocNativePDF

@Suite("Native PDF equations")
struct EquationTests {
    private func render(_ source: String, geometry: NativePDFPageGeometry = .init(), notes: NativePDFNotePlacement = .footnotes,
                        sink: NativePDFNoteSink? = nil, style: NativePDFStyle = .init()) throws -> PageLayout {
        let document = AdocParser().parse(text: source, xadOptions: .init(enabled: true))
        let result = try NativePDFRenderer(options: .init(style: style, pageGeometry: geometry, notePlacement: notes, noteSink: sink)).render(document)
        return try JSONDecoder().decode(PageLayout.self, from: result.layoutJSON)
    }

    private func check(_ layout: PageLayout) throws {
        #expect(!layout.equations.isEmpty)
        for equation in layout.equations {
            #expect(equation.x >= layout.columnX(equation.column, page: equation.page) - 0.00001)
            #expect(equation.x + equation.box.width <= layout.columnX(equation.column, page: equation.page) + layout.columnWidth + 0.00001)
            #expect(equation.baseline - equation.box.ascent >= layout.top - 0.00001)
            #expect(equation.baseline + equation.box.descent <= layout.height - layout.bottom + 0.00001)
            let line = try #require(layout.lines.first { $0.blockID == equation.blockID && $0.page == equation.page && abs($0.baseline-equation.baseline) < 0.00001 })
            #expect(equation.baseline - equation.box.ascent >= line.top - 0.00001)
            #expect(equation.baseline + equation.box.descent <= line.top + line.leading + 0.00001)
        }
        for row in layout.tableRows {
            for index in row.cells.flatMap(\.lineIndices) {
                let line = layout.lines[index]
                #expect(line.top >= row.top - 0.00001)
                #expect(line.top + line.leading <= row.top + row.height + 0.00001)
            }
        }
    }

    @Test
    func latexAndAsciiMathShareFractionRootAndScriptGeometry() throws {
        let fonts = try FontCatalog()
        let latex = try Equation(kind: .latex, source: #"\sqrt{\frac{x_1^2}{1+y}}"#, display: false)
        let ascii = try Equation(kind: .asciimath, source: "sqrt(frac(x_1^2,1+y))", display: false)
        #expect(latex.expression == ascii.expression)
        let a = fonts.equation(latex, size: 12), b = fonts.equation(ascii, size: 12)
        #expect(a.width == b.width && a.ascent == b.ascent && a.descent == b.descent)
        #expect(a.rules.count >= 5)
        #expect(a.glyphs.contains { $0.text == "𝑥" && $0.size < 12 && $0.y > 0 })
        #expect(a.glyphs.contains { $0.text == "𝑦" && $0.y < 0 })
    }

    @Test
    func scriptAttachmentKeepsSubAndSupSeparateAndAcceptsEitherOrder() throws {
        let fonts = try FontCatalog()
        let a = try Equation(kind: .latex, source: "x_i^2", display: false)
        let b = try Equation(kind: .latex, source: "x^2_i", display: false)
        #expect(a.expression == b.expression)
        let box = fonts.equation(a,size:12)
        let sub = try #require(box.glyphs.first { $0.text == "𝑖" })
        let sup = try #require(box.glyphs.first { $0.text == "2" })
        #expect(sub.y < 0 && sup.y > 0)
        #expect(sub.x == sup.x)
        let negative = fonts.equation(try Equation(kind:.latex,source:"-x",display:false),size:12)
        #expect(negative.glyphs.first?.text == "−")
        let expected = EquationTypesetter(fonts:fonts).glyph("−",size:12).width + EquationTypesetter(fonts:fonts).glyph("𝑥",size:12).width
        #expect(abs(negative.width-expected)<0.00001)
    }

    @Test
    func displayLimitsAndFencesUseTheirFullInkHeight() throws {
        let fonts = try FontCatalog()
        let inline = try Equation(kind: .latex, source: #"\sum_{i=1}^{n} x_i"#, display: false)
        let display = try Equation(kind: .latex, source: inline.source, display: true)
        let small = fonts.equation(inline,size:12), large = fonts.equation(display,size:12)
        #expect(large.ascent + large.descent > small.ascent + small.descent)
        let fenced = fonts.equation(try Equation(kind: .latex, source: #"\left(\frac{a}{b}\right)"#, display: true),size:12)
        #expect(fenced.glyphs.contains { $0.text == "(" && $0.size > 12 })
        #expect(fenced.glyphs.contains { $0.text == ")" && $0.size > 12 })
    }

    @Test
    func glyphInkBoundsMatchIndependentHarfBuzzExtents() throws {
        let files = try NativePDFFontSet.bundled()
        let data = try Data(contentsOf: files.math ?? NativePDFFontSet.bundledMath())
        let blob = try #require(data.withUnsafeBytes { hb_blob_create($0.baseAddress?.assumingMemoryBound(to: CChar.self), UInt32(data.count), HB_MEMORY_MODE_DUPLICATE,nil,nil) })
        defer { hb_blob_destroy(blob) }
        let face = hb_face_create(blob,0); defer { hb_face_destroy(face) }
        let font = hb_font_create(face); defer { hb_font_destroy(font) }
        hb_ot_font_set_funcs(font)
        let units = Double(hb_face_get_upem(face))
        let bounds = try MathFontBounds(data:data)
        for scalar in "𝑥𝑦ℎ𝜋∑∫()".unicodeScalars {
            var gid: UInt32 = 0
            #expect(hb_font_get_nominal_glyph(font,scalar.value,&gid) != 0)
            var ink = hb_glyph_extents_t()
            #expect(hb_font_get_glyph_extents(font,gid,&ink) != 0)
            let measured = bounds.ink(Int(gid),size:12)
            #expect(abs(measured.left - Double(ink.x_bearing)*12/units) < 0.00001)
            #expect(abs(measured.right - Double(ink.x_bearing+ink.width)*12/units) < 0.00001)
            #expect(abs(measured.top - Double(ink.y_bearing)*12/units) < 0.00001)
            #expect(abs(measured.bottom - Double(ink.y_bearing+ink.height)*12/units) < 0.00001)
        }
    }

    @Test
    func inlineEquationsRemainAtomicAndIncreaseRowHeightAcrossPages() throws {
        let paragraph = #"Before $\frac{x_1^2}{1+\sqrt{y}}$ after the equation and some wrapping text."#
        let layout = try render(Array(repeating: paragraph, count: 15).joined(separator: "\n\n"),
            geometry: .init(width: 250,height:230,left:25,right:25,top:25,bottom:25))
        #expect(layout.pageCount > 1)
        #expect(layout.equations.count == 15)
        #expect(layout.lines.contains { $0.leading > NativePDFStyle()[.body].leading })
        for paragraph in layout.paragraphSources {
            let actual = layout.lines.filter { $0.blockID == paragraph.blockID }.flatMap(\.runs).filter { $0.equation != nil }
            #expect(actual.count == 1)
        }
        for page in 0..<layout.pageCount {
            let lines = layout.lines.filter { $0.page == page }.sorted { $0.top < $1.top }
            for (a,b) in zip(lines,lines.dropFirst()) { #expect(a.top+a.leading <= b.top+0.00001) }
        }
        try check(layout)
    }

    @Test
    func dollarDisplaySplitsProseAndMacroBlocksCenterInTheirColumn() throws {
        let layout = try render(#"Before $$\frac{1}{2}$$ after."# + "\n\nstem::[x^2+y^2=c^2]",
            geometry:.init(columns:2))
        #expect(layout.equations.count == 2)
        #expect(layout.equations.allSatisfy { $0.display })
        #expect(layout.lines.map(\.kind) == [.paragraph,.equation,.paragraph,.equation])
        for equation in layout.equations {
            let center = layout.columnX(equation.column,page:equation.page)+layout.columnWidth/2
            #expect(abs(equation.x+equation.box.width/2-center) < 0.00001)
        }
        try check(layout)
    }

    @Test
    func displaySplittingPreservesFootnoteOnlyProseAndAdjacentMath() throws {
        let layout = try render(#"footnote:[Before.] $$x^2$$ footnote:[After.]"#)
        #expect(layout.equations.count == 1)
        #expect(layout.footnoteSources.count == 2)
        #expect(layout.lines.filter { $0.kind == .paragraph }.flatMap(\.runs).filter { $0.footnote != nil }.count == 2)
        let adjacent = try render(#"$x$$y$"#)
        #expect(adjacent.equations.count == 2)
    }

    @Test(arguments:["left","center","right"])
    func blockAlignmentOverridesTheAPIStyle(_ alignment: String) throws {
        var style = NativePDFStyle(); style.equationAlignment = .right
        let layout = try render("[stem,align=\(alignment)]\n++++\nx^2\n++++",style:style)
        let equation = try #require(layout.equations.first)
        let spare = layout.columnWidth-equation.box.width
        let expected = alignment == "left" ? layout.left : alignment == "center" ? layout.left+spare/2 : layout.left+spare
        #expect(abs(equation.x-expected)<0.00001)
        try check(layout)
    }

    @Test(arguments:["top","bottom","none"])
    func equationCaptionsCountersReferencesAndListsKeepOneIdentity(_ position: String) throws {
        let source = """
        :counters: {eq:{start:0,format:"Equation {n}"}}
        :counter-map: {equation:"eq"}
        :objects: {equation:{caption:{position:"\(position)",align:"center"}}}

        listof::equation[]

        See <<identity>>.

        [[identity]]
        .Energy
        [stem]
        ++++
        E=mc^2
        ++++
        """
        let layout = try render(source)
        let object = try #require(layout.registeredObjects.first { $0.object.kind == "equation" })
        #expect(object.object.number == 0)
        let equation = try #require(layout.equations.first)
        let caption = try #require(layout.captions.first { $0.kind == "equation" })
        let destination = try #require(layout.destinations.first { $0.id == "identity" })
        #expect(destination.page == equation.page)
        #expect(layout.generatedEntries.count == 1)
        if position == "none" { #expect(caption.lineIndices.isEmpty) }
        else {
            let line = try #require(caption.lineIndices.first.map { layout.lines[$0] })
            #expect(line.page == equation.page && line.column == equation.column)
            #expect(position == "top" ? line.top+line.leading <= equation.baseline-equation.box.ascent : line.top >= equation.baseline+equation.box.descent)
        }
        try check(layout)
    }

    @Test(arguments:NativePDFNotePlacement.allCases)
    func tallEquationsFitTableCellsAndAllNotePlacements(_ placement: NativePDFNotePlacement) throws {
        let source = #"""
        Body with a note.footnote:[Inside stem:[\frac{1}{1+x^2}] the note.]

        |===
        | Tall stem:[\frac{a}{\sqrt{1+b}}] | Next cell
        |===
        """#
        let layout = try render(source,notes:placement)
        #expect(layout.equations.count == 2)
        #expect(layout.equations.allSatisfy { !$0.box.rules.isEmpty })
        #expect(layout.equations.contains { $0.source == #"\frac{a}{\sqrt{1+b}}"# })
        if placement == .footnotes { #expect(layout.footnotes.count == 1) }
        else { #expect(layout.endnotes.count == 1) }
        try check(layout)
    }

    @Test
    func linkedEquationsHaveAnnotationsCoveringTheirInk() throws {
        let layout = try render(#"https://example.com[stem:[\frac{a^2}{b_1}]]"#)
        let equation = try #require(layout.equations.first)
        let link = try #require(layout.links.first)
        #expect(link.x <= equation.x)
        #expect(link.x+link.width >= equation.x+equation.box.width-0.00001)
        #expect(link.top <= equation.baseline-equation.box.ascent+0.00001)
        #expect(link.top+link.height >= equation.baseline+equation.box.descent-0.00001)
        try check(layout)
    }

    @Test(arguments:["", #"\unknown{x}"#, #"\frac{x}"#, #"\sqrt[3]{x}"#, "{x", "x}", "x^^2", "x_i_j", #"\begin{unsupported}x\end{unsupported}"#, #"\left(x\right]"#])
    func unsupportedOrMalformedEquationsFailExplicitly(_ source: String) {
        #expect(throws: NativePDFError.self) { try Equation(kind:.latex,source:source,display:false) }
    }

    @Test
    func unsupportedGlyphsAndUnbracedDeepTreesFailExplicitly() throws {
        #expect(throws: NativePDFError.self) { try render(#"stem::[\text{🕸}]"#) }
        #expect(throws: NativePDFError.self) { try Equation(kind:.latex, source:String(repeating:#"\sqrt"#,count:60)+"x", display:false) }
        #expect(throws: NativePDFError.self) { try Equation(kind:.asciimath, source:Array(repeating:"a",count:8000).joined(separator:"/"), display:false) }
        var style = NativePDFStyle()
        style[.equation] = .init(size:80,leading:100)
        #expect(throws: NativePDFError.self) { try render(#"stem::[\frac{x}{y}]"#,geometry:.init(width:220,height:140,left:25,right:25,top:25,bottom:25),style:style) }
    }

    @Test
    func oversizedAndDeeplyNestedEquationsFailBeforePainting() throws {
        #expect(throws: NativePDFError.self) { try Equation(kind:.latex,source:String(repeating:"{",count:50)+"x"+String(repeating:"}",count:50),display:false) }
        #expect(throws: NativePDFError.self) { try render("stem::["+String(repeating:"x",count:200)+"]") }
        #expect(throws: NativePDFError.self) { try render("stem::["+String(repeating:#"\frac{a}{"#,count:35)+"b"+String(repeating:"}",count:35)+"]",geometry:.init(width:200,height:140,left:25,right:25,top:25,bottom:25)) }
    }
}
