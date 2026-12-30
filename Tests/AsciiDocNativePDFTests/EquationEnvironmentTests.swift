import Foundation
import AsciiDocCore
import Testing
@testable import AsciiDocNativePDF

@Suite("Native PDF equation environments")
struct EquationEnvironmentTests {
    private func equation(_ source: String, display: Bool = true) throws -> Equation {
        try Equation(kind: .latex, source: source, display: display)
    }
    private func box(_ source: String, display: Bool = true) throws -> MathBox {
        try FontCatalog().equation(equation(source, display: display), size: 12)
    }
    private func render(_ source: String, geometry: NativePDFPageGeometry = .init(), notes: NativePDFNotePlacement = .footnotes) throws -> PageLayout {
        let document = AdocParser().parse(text: source, xadOptions: .init(enabled: true))
        let result = try NativePDFRenderer(options: .init(pageGeometry: geometry, notePlacement: notes)).render(document)
        return try JSONDecoder().decode(PageLayout.self, from: result.layoutJSON)
    }
    private func check(_ box: MathBox) {
        for grid in box.grids {
            #expect(grid.x >= -0.00001 && grid.x+grid.width <= box.width+0.00001)
            #expect(grid.y+grid.ascent <= box.ascent+0.00001 && grid.descent-grid.y <= box.descent+0.00001)
            for cell in grid.cells {
                let left = grid.columnOrigins[cell.column], width = grid.columnWidths[cell.column]
                #expect(cell.x >= left-0.00001 && cell.x+cell.width <= left+width+0.00001)
                let expected: Double = switch grid.alignments[cell.column] {
                case .left: left
                case .center: left+(width-cell.width)/2
                case .right: left+width-cell.width
                }
                #expect(abs(cell.x-expected)<0.00001)
                #expect(abs(cell.y-grid.rowBaselines[cell.row])<0.00001)
                #expect(cell.ascent <= grid.rowAscents[cell.row]+0.00001)
                #expect(cell.descent <= grid.rowDescents[cell.row]+0.00001)
            }
            for row in grid.rowBaselines.indices.dropLast() {
                let upperBottom = grid.rowBaselines[row]-grid.rowDescents[row]
                let lowerTop = grid.rowBaselines[row+1]+grid.rowAscents[row+1]
                #expect(abs(upperBottom-lowerTop-grid.rowGaps[row])<0.00001)
            }
        }
    }

    @Test(arguments: ["matrix", "pmatrix", "bmatrix", "Bmatrix", "vmatrix", "Vmatrix", "smallmatrix"])
    func matrixVariantsMeasureTheSameCellsAndUseTheirOwnDelimiters(_ name: String) throws {
        let value = try box("\\begin{\(name)}1&22\\\\333&4\\end{\(name)}")
        let grid = try #require(value.grids.first)
        #expect(grid.environment == name && grid.cells.count == 4)
        #expect(grid.columnWidths.count == 2 && grid.rowBaselines.count == 2)
        #expect(grid.alignments == [.center,.center])
        let delimiter: String? = ["pmatrix":"(","bmatrix":"[","Bmatrix":"{","vmatrix":"|","Vmatrix":"‖"][name]
        if let delimiter { #expect(value.glyphs.contains { $0.text == delimiter && $0.scaleY > 1 }) }
        if name == "smallmatrix" { #expect(value.glyphs.allSatisfy { $0.size < 12 }) }
        check(value)
    }

    @Test(arguments: ["[[a,b],[c,d]]", "[(a,b),(c,d)]", "((a,b),(c,d))", "((a),(b))", "[[a,b]]", "[[a]]"])
    func asciiMathRowListsProduceMeasuredMatrices(_ source: String) throws {
        let fonts = try FontCatalog()
        let expression = try Equation(kind:.asciimath,source:source,display:false)
        let value = fonts.equation(expression,size:12)
        #expect(value.grids.count == 1)
        #expect(value.grids.first?.columnWidths.count == (["((a),(b))", "[[a]]"].contains(source) ? 1 : 2))
        #expect(value.grids.first?.rowBaselines.count == (["[[a,b]]", "[[a]]"].contains(source) ? 1 : 2))
        check(value)
        let ordinary = try Equation(kind:.asciimath,source:"((a+b))",display:false)
        #expect(fonts.equation(ordinary,size:12).grids.isEmpty)
    }

    @Test
    func asciiMathNestedMatricesUseTheSameGeometryAsLatex() throws {
        let fonts = try FontCatalog()
        let ascii = try Equation(kind:.asciimath,source:"[[frac(1,x),[[a,b],[c,d]]],[sqrt(y),z]]",display:true)
        let latex = try equation(#"\begin{bmatrix}\frac{1}{x}&\begin{bmatrix}a&b\\c&d\end{bmatrix}\\\sqrt{y}&z\end{bmatrix}"#)
        #expect(ascii.expression == latex.expression)
        let value = fonts.equation(ascii,size:12)
        #expect(value.grids.count > 1)
        check(value)
    }

    @Test
    func nestedMatricesAndTallCellsPropagateInkAndKeepDelimitersNarrow() throws {
        let value = try box(#"\begin{pmatrix}\frac{1}{x}&\begin{bmatrix}a&b\\c&d\end{bmatrix}\\\sqrt{y}&z\end{pmatrix}"#)
        #expect(value.grids.count == 2)
        #expect(value.rules.count > 0)
        let tall = try box(#"\begin{pmatrix}1\\2\\3\\4\\5\end{pmatrix}"#)
        let short = try box(#"\begin{pmatrix}1\\2\end{pmatrix}"#)
        let shortBracket = try #require(short.glyphs.first { $0.text == "(" })
        let tallBracket = try #require(tall.glyphs.first { $0.text == "(" })
        #expect(tallBracket.size == shortBracket.size)
        #expect(tallBracket.scaleY > shortBracket.scaleY)
        #expect(abs(tall.width-short.width)<0.00001)
        let explicit = try box(#"\left[\begin{matrix}a\\b\\c\end{matrix}\right]"#)
        #expect(explicit.glyphs.contains { $0.text == "[" && $0.scaleY > 1 })
        check(value); check(tall); check(explicit)
    }

    @Test
    func alignedRowsShareRelationAndPairEdges() throws {
        let value = try box(#"\begin{aligned}x&=1 & u&=2\\long&=\frac{a}{b} & v&=3\\&+z\end{aligned}"#)
        let grid = try #require(value.grids.first)
        #expect(grid.alignments == [.right,.left,.right,.left])
        #expect(grid.cells.count == 12)
        let relationCells = grid.cells.filter { $0.column == 1 }
        #expect(Set(relationCells.map(\.x)).count == 1)
        let lhs = grid.cells.filter { $0.column == 0 }
        #expect(lhs.allSatisfy { abs($0.x+$0.width-grid.columnWidths[0])<0.00001 })
        #expect(grid.columnOrigins[2]-grid.columnOrigins[1]-grid.columnWidths[1] >= 24-0.00001)
        check(value)
    }

    @Test
    func alignedatCountControlsPairsAndSuppressesAutomaticPairSpace() throws {
        let ordinary = try box(#"\begin{aligned}a&=1&b&=2\\c&=3&d&=4\end{aligned}"#)
        let counted = try box(#"\begin{alignedat}{2}a&=1&b&=2\\c&=3&d&=4\end{alignedat}"#)
        #expect(abs(ordinary.width-counted.width-24)<0.00001)
        #expect(counted.grids.first?.columnWidths.count == 4)
        check(counted)
    }

    @Test(arguments: ["align", "align*", "alignat", "alignat*", "split", "gathered", "gather", "gather*"])
    func displayAlignmentEnvironmentsHaveMeasuredRows(_ name: String) throws {
        let gathered = name.hasPrefix("gather")
        let count = name.hasPrefix("alignat") ? "{1}" : ""
        let body = gathered ? #"x=1\\long=2"# : #"x&=1\\long&=2"#
        let value = try box("\\begin{\(name)}\(count)\(body)\\end{\(name)}")
        #expect(value.grids.first?.rowBaselines.count == 2)
        #expect(value.grids.first?.alignments == (gathered ? [.center] : [.right,.left]))
        check(value)
    }

    @Test
    func arraysAndCasesHonorTheirColumnAlignment() throws {
        let array = try box(#"\begin{array}{lcr}a&bb&ccc\\long&x&y\end{array}"#)
        #expect(array.grids.first?.alignments == [.left,.center,.right])
        let cases = try box(#"f(x)=\begin{cases}x^2&\text{if }x\ge0\\-x&\text{otherwise}\end{cases}"#)
        #expect(cases.grids.first?.alignments == [.left,.left])
        #expect(cases.glyphs.contains { $0.text == "{" && $0.scaleY > 1 })
        #expect(!cases.glyphs.contains { $0.text == "}" })
        check(array); check(cases)
    }

    @Test(arguments: ["t", "c", "b"])
    func inlinePositionSelectsFirstCenterOrLastBaseline(_ position: String) throws {
        let value = try box("\\begin{aligned}[\(position)]x&=1\\\\y&=2\\end{aligned}", display:false)
        let grid = try #require(value.grids.first)
        if position == "t" { #expect(abs(try #require(grid.rowBaselines.first))<0.00001) }
        if position == "b" { #expect(abs(try #require(grid.rowBaselines.last))<0.00001) }
        if position == "c" { #expect(abs((grid.ascent-grid.descent)/2-3)<0.00001) }
        check(value)
    }

    @Test
    func emptyCellsRaggedRowsAndFinalRowSeparatorArePreserved() throws {
        let value = try box(#"\begin{matrix}a&&b\\&c\\\end{matrix}"#)
        let grid = try #require(value.grids.first)
        #expect(grid.cells.count == 6)
        #expect(grid.rowBaselines.count == 2)
        #expect(grid.cells.filter { $0.width == 0 }.count == 3)
        let blank = try box(#"\begin{matrix}a\\\\b\end{matrix}"#)
        #expect(blank.grids.first?.rowBaselines.count == 3)
        check(value); check(blank)
    }

    @Test
    func extraRowSpacingIsAddedToTheMeasuredInkGap() throws {
        let ordinary = try box(#"\begin{matrix}a\\b\end{matrix}"#)
        for (literal,points) in [("2pt",2.0),("0.5em",6.0),("1ex",6.0),("1mm",72.0/25.4)] {
            let spaced = try box("\\begin{matrix}a\\\\[\(literal)]b\\end{matrix}")
            #expect(abs(spaced.ascent+spaced.descent-ordinary.ascent-ordinary.descent-points)<0.00001)
            check(spaced)
        }
    }

    @Test
    func inlineMatricesReserveSpaceAndStayAtomicDuringPagination() throws {
        let paragraph = #"Before $\begin{pmatrix}\frac{a}{b}&c\\d&e\end{pmatrix}$ after the matrix and wrapping text."#
        let layout = try render(Array(repeating:paragraph,count:10).joined(separator:"\n\n"),
            geometry:.init(width:280,height:260,left:25,right:25,top:25,bottom:25))
        #expect(layout.pageCount > 1 && layout.equations.count == 10)
        for value in layout.equations {
            let line = try #require(layout.lines.first { $0.blockID == value.blockID && abs($0.baseline-value.baseline)<0.00001 && $0.page == value.page })
            #expect(line.top <= value.baseline-value.box.ascent+0.00001)
            #expect(line.top+line.leading >= value.baseline+value.box.descent-0.00001)
            #expect(value.baseline-value.box.ascent >= layout.top-0.00001)
            #expect(value.baseline+value.box.descent <= layout.height-layout.bottom+0.00001)
            check(value.box)
        }
        for page in 0..<layout.pageCount {
            let lines = layout.lines.filter { $0.page == page }.sorted { $0.top < $1.top }
            for (a,b) in zip(lines,lines.dropFirst()) { #expect(a.top+a.leading <= b.top+0.00001) }
        }
    }

    @Test(arguments: NativePDFNotePlacement.allCases)
    func nestedEnvironmentsFitTablesAndAllNotePlacements(_ placement: NativePDFNotePlacement) throws {
        let source = #"""
        A note.footnote:[stem:[\begin{smallmatrix}a&b\\c&d\end{smallmatrix}]]

        |===
        | stem:[\begin{bmatrix}\frac{1}{x}&y\\\\z&1\end{bmatrix}] | Normal cell
        |===
        """#
        let layout = try render(source,notes:placement)
        #expect(layout.equations.count == 2)
        #expect(layout.equations.allSatisfy { !$0.box.grids.isEmpty })
        let row = try #require(layout.tableRows.first)
        for index in row.cells.flatMap(\.lineIndices) {
            let line = layout.lines[index]
            #expect(line.top >= row.top-0.00001 && line.top+line.leading <= row.top+row.height+0.00001)
        }
    }

    @Test
    func textAmpersandsAndNestedSeparatorsStayInsideTheirOwnCells() throws {
        let value = try box(#"\begin{matrix}\text{a&b}&\&\\{x}&\begin{matrix}p&q\\r&s\end{matrix}\end{matrix}"#)
        #expect(value.grids.count == 2)
        let outer = try #require(value.grids.last)
        #expect(outer.cells.count == 4 && outer.columnWidths.count == 2)
        #expect(value.glyphs.contains { $0.text == "a&b" })
        #expect(value.glyphs.contains { $0.text == "&" })
        check(value)
    }

    @Test
    func aDisplayMatrixMovesIntactWithItsCaptionAndReferenceDestination() throws {
        let source = #"""
        :counters: {eq:{start:1,format:"Equation {n}"}}
        :counter-map: {equation:"eq"}
        :objects: {equation:{caption:{position:"bottom"}}}

        A short lead paragraph.

        Another short paragraph.

        A third short paragraph.

        See <<matrix>> before the display.

        [[matrix]]
        .An intact matrix
        [stem]
        ++++
        \begin{bmatrix}1\\2\\3\\4\\5\\6\end{bmatrix}
        ++++
        """#
        let layout = try render(source,geometry:.init(width:340,height:280,left:30,right:30,top:30,bottom:30,columns:2,columnGap:20))
        let value = try #require(layout.equations.first)
        #expect(value.column > 0 || value.page > 0)
        let caption = try #require(layout.captions.first { $0.kind == "equation" })
        #expect(caption.lineIndices.allSatisfy { layout.lines[$0].page == value.page && layout.lines[$0].column == value.column })
        let destination = try #require(layout.destinations.first { $0.id == "matrix" })
        #expect(destination.page == value.page && destination.column == value.column)
        #expect(layout.registeredObjects.first { $0.object.kind == "equation" }?.object.number == 1)
    }

    @Test
    func linkedScaledDelimitersStayInsideTheirAnnotation() throws {
        let layout = try render(#"link:https://example.com[$\begin{pmatrix}a\\b\\c\end{pmatrix}$]"#)
        let value = try #require(layout.equations.first)
        let link = try #require(layout.links.first)
        #expect(value.box.glyphs.contains { $0.scaleY > 1 })
        #expect(link.x <= value.x+0.00001 && link.x+link.width >= value.x+value.box.width-0.00001)
        #expect(link.top <= value.baseline-value.box.ascent+0.00001)
        #expect(link.top+link.height >= value.baseline+value.box.descent-0.00001)
    }

    @Test(arguments: [
        #"\begin{matrix}a&b\end{pmatrix}"#, #"\begin{aligned}x&=1"#,
        #"\begin{gathered}x&y\end{gathered}"#, #"\begin{split}a&b&c\end{split}"#,
        #"\begin{alignedat}a&b\end{alignedat}"#, #"\begin{alignedat}{0}a\end{alignedat}"#,
        #"\begin{alignedat}{1}a&b&c\end{alignedat}"#, #"\begin{array}{c|c}a&b\end{array}"#,
        #"\begin{array}{c}a&b\end{array}"#, #"\begin{cases}a&b&c\end{cases}"#,
        #"\begin{matrix}&\\&\end{matrix}"#, #"\begin{matrix}a\\[-1pt]b\end{matrix}"#,
        #"\begin{matrix}a\\[x]b\end{matrix}"#, #"\begin{aligned}[x]a&b\end{aligned}"#,
        #"\begin{unknown}x\end{unknown}"#, #"\begin{matrix}a\hline b\end{matrix}"#,
        "a&b", #"a\\b"#, #"\end{matrix}"#
    ])
    func malformedOrUnsupportedEnvironmentsFailExplicitly(_ source: String) {
        #expect(throws:NativePDFError.self) { try equation(source) }
    }

    @Test
    func environmentLimitsAndOversizedBoxesFailBeforePainting() throws {
        #expect(throws:NativePDFError.self) { try equation(#"\begin{matrix}"#+Array(repeating:"a",count:33).joined(separator:"&")+#"\end{matrix}"#) }
        #expect(throws:NativePDFError.self) { try equation(#"\begin{matrix}"#+Array(repeating:"a",count:65).joined(separator:#"\\"#)+#"\end{matrix}"#) }
        #expect(throws:NativePDFError.self) { try equation(#"\begin{matrix}"#+Array(repeating:Array(repeating:"a",count:32).joined(separator:"&"),count:17).joined(separator:#"\\"#)+#"\end{matrix}"#) }
        #expect(throws:NativePDFError.self) { try equation(#"\begin{align}x&=1\end{align}"#,display:false) }
        #expect(throws:NativePDFError.self) { try render("[stem]\n++++\n" + #"\begin{matrix}"#+Array(repeating:"a",count:12).joined(separator:#"\\"#)+#"\end{matrix}"#+"\n++++",geometry:.init(width:220,height:160,left:25,right:25,top:25,bottom:25)) }
    }
}
