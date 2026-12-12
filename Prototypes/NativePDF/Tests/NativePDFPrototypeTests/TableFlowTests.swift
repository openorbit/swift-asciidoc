import Foundation
import AsciiDocCore
import Testing
@testable import AsciiDocNativePDF
@testable import NativePDFSpecimens

@Suite("Native tables")
struct TableFlowTests {
    private let small = PageGeometry(width: 350, height: 300, left: 20, right: 20, top: 30, bottom: 30)
    private func flow(_ table: AdocTable) throws -> [FlowBlock] {
        try SemanticFlow.blocks(from: AdocDocument(blocks: [.table(table)]))
    }
    private func table(rows: Int = 10, headers: Int = 1) -> AdocTable {
        AdocTable(rows: (0..<rows).map { index in
            .init(cells: [.init(text: "Row \(index)"), .init(text: "Value \(index)")])
        }, headerRowCount: headers)
    }

    @Test
    func proportionalColumnsAndRepetitionAreMeasuredInsidePadding() throws {
        var source = table()
        source.meta.attributes["cols"] = "1,>3"
        let measured = try TableRequest(source).measure(fonts: FontCatalog(), width: 300, capacity: 300)
        #expect(measured.widths == [75, 225])
        #expect(measured.rows[1].cells[1].alignment == .right)
        source.meta.attributes["cols"] = "2*^"
        let repeated = try TableRequest(source).measure(fonts: FontCatalog(), width: 300, capacity: 300)
        #expect(repeated.widths == [150, 150])
        #expect(repeated.rows[1].cells.allSatisfy { $0.alignment == .center })
    }

    @Test
    func rowsRemainAtomicAndHeadersRepeatAcrossColumnsAndPages() throws {
        let layout = try Paginator(fonts: FontCatalog()).layout(flow(table(rows: 18)),
            geometry: .init(width: 500, height: 300, left: 20, right: 20, top: 30, bottom: 30, columns: 2))
        #expect(layout.pageCount == 2)
        let fragments = Dictionary(grouping: layout.tableRows) { $0.page * 2 + $0.column }
        #expect(fragments.count == 3)
        for (region, rows) in fragments {
            #expect(rows.first?.isHeader == true)
            #expect(rows.first?.repeatedHeader == (region > 0))
            #expect(rows.count > 1)
            for row in rows {
                #expect(row.top >= layout.top && row.top + row.height <= layout.height - layout.bottom)
                #expect(row.cells.flatMap(\.lineIndices).allSatisfy {
                    layout.lines[$0].page == row.page && layout.lines[$0].column == row.column
                })
            }
        }
        #expect(layout.tableRows.filter { !$0.isHeader }.map(\.sourceRow) == Array(1..<18))
    }

    @Test
    func captionAndHeadingStayWithHeaderAndFirstBodyRow() throws {
        let source = """
        A paragraph before the heading fills some of the first column with words.

        == Heading

        .Caption
        [cols="1,1",options="header"]
        |===
        | Key | Value
        | first | A longer value wraps to several lines inside this narrow cell.
        | second | Short
        |===
        """
        let blocks = try makeBlocks(source)
        let layout = try Paginator(fonts: FontCatalog()).layout(blocks,
            geometry: .init(width: 250, height: 300, left: 20, right: 20, top: 30, bottom: 30))
        let row = try #require(layout.tableRows.first)
        let caption = try #require(layout.lines.first { $0.kind == .caption })
        let heading = try #require(layout.lines.first { $0.kind == .heading })
        #expect(heading.page == row.page && caption.page == row.page)
        #expect(layout.tableRows[1].page == row.page)
    }

    @Test
    func cellAlignmentAndStylesDoNotLoseText() throws {
        let source = AdocTable(rows: [.init(cells: [
            .init(text: "short", horizontalAlignment: .center, verticalAlignment: .middle),
            .init(text: "*Strong* and _emphasis_ with `code` and a long description that wraps to several lines.")
        ]), .init(cells: [
            .init(text: "bottom", horizontalAlignment: .right, verticalAlignment: .bottom),
            .init(text: "Another much longer description to give the second row several lines of height.")
        ])])
        let layout = try Paginator(fonts: FontCatalog()).layout(flow(source), geometry: small)
        let first = layout.tableRows[0]
        let cell = first.cells[0]
        let line = layout.lines[cell.lineIndices[0]]
        #expect(abs(line.x - cell.x - (cell.width - line.width) / 2) < 0.00001)
        #expect(abs(line.baseline - first.top - 6 - (first.height - 12 - 15) / 2 - 10) < 0.00001)
        let last = layout.tableRows[1]
        let bottom = layout.lines[last.cells[0].lineIndices[0]]
        #expect(abs(bottom.baseline - last.top - last.height + 11) < 0.00001)
        #expect(Set(layout.lines.flatMap(\.runs).map(\.style)) == [.regular, .bold, .italic, .code])
        #expect(layout.tableSources[0].rows[0][1].contains("Strong and emphasis with code"))
    }

    @Test
    func emptyCellsAndHeaderOnlyTablesStillHaveGeometry() throws {
        let source = AdocTable(rows: [.init(cells: [.init(text: ""), .init(text: "")])], headerRowCount: 1)
        let layout = try Paginator(fonts: FontCatalog()).layout(flow(source), geometry: small)
        #expect(layout.pageCount == 1 && layout.tableRows.count == 1)
        #expect(layout.tableRows[0].height == 27)
        #expect(layout.lines.count == 2 && layout.lines.allSatisfy { $0.text.isEmpty })
    }

    @Test
    func multipleHeaderRowsRepeatAsOneGroup() throws {
        let layout = try Paginator(fonts: FontCatalog()).layout(flow(table(rows: 12, headers: 2)), geometry: small)
        let regions = Dictionary(grouping: layout.tableRows, by: \.page)
        #expect(regions.count == 2)
        for rows in regions.values {
            #expect(rows.prefix(2).map(\.sourceRow) == [0, 1])
            #expect(rows.dropFirst(2).allSatisfy { !$0.isHeader })
        }
    }

    @Test
    func oversizedRowsAndHeaderGroupsFailInsteadOfLooping() throws {
        let fonts = try FontCatalog()
        var source = table(rows: 2)
        source.rows[1].cells[1].text = String(repeating: "A very long cell. ", count: 100)
        #expect(throws: NativePDFError.self) { try Paginator(fonts: fonts).layout(flow(source), geometry: small) }
        #expect(throws: NativePDFError.self) {
            try Paginator(fonts: fonts).layout(flow(table(rows: 10, headers: 10)), geometry: small)
        }
    }

    @Test(arguments: [",", "0,1", "-1,2", "1.5,2", "2*a", "1,1,1", "100*", "a,b", "1,1000000000"])
    func unsupportedColumnSpecsFail(_ spec: String) throws {
        var source = table(rows: 1)
        source.meta.attributes["cols"] = spec
        #expect(throws: NativePDFError.self) {
            try TableRequest(source).measure(fonts: FontCatalog(), width: 300, capacity: 300)
        }
    }

    @Test
    func spansRaggedGridsAndNestedBlocksFailExplicitly() throws {
        var source = table()
        source.rows[0].cells[0].columnSpan = 2
        #expect(throws: NativePDFError.self) { try TableRequest(source) }
        source = table()
        source.rows[0].cells[0].rowSpan = 2
        #expect(throws: NativePDFError.self) { try TableRequest(source) }
        source = table()
        source.rows[0].cells.removeLast()
        #expect(throws: NativePDFError.self) { try TableRequest(source) }
        source = table()
        source.rows[0].cells[0].style = .asciidoc
        #expect(throws: NativePDFError.self) { try TableRequest(source) }
        source = table()
        source.meta.options = ["footer"]
        #expect(throws: NativePDFError.self) { try TableRequest(source) }
    }

    @Test
    func bundledTablesPreserveListRegionAndRestoreProseIndent() throws {
        let source = try String(contentsOf: NativePDFSpike.resource("table-specimen", extension: "adoc"), encoding: .utf8)
        let doc = AdocParser().parse(text: source, xadOptions: .init(enabled: true))
        let layout = try Paginator(fonts: FontCatalog()).layout(SemanticFlow.blocks(from: doc),
            geometry: PageGeometry.resolve(doc, columns: 2, columnGap: 24))
        #expect(layout.pageCount == 2)
        #expect(Set(layout.lines.map { $0.page * 2 + $0.column }).count == 4)
        #expect(layout.tableSources.count == 3)
        #expect(layout.tableRows.contains { $0.repeatedHeader })
        let itemRow = try #require(layout.tableRows.first { row in
            row.cells.flatMap(\.lineIndices).contains { layout.lines[$0].listItemID != nil }
        })
        let itemLine = layout.lines[itemRow.cells[0].lineIndices[0]]
        let parent = try #require(layout.lines.first { $0.listItemID == itemLine.listItemID && $0.marker != nil })
        #expect(abs(itemRow.x - layout.columnX(itemRow.column) - parent.indent) < 0.00001)
        let final = try #require(layout.lines.last)
        #expect(final.kind == .paragraph && final.listItemID == nil && final.indent == 0)
    }
}
