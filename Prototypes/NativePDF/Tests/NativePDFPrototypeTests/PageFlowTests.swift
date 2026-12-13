import Foundation
import AsciiDocCore
import Testing
@testable import AsciiDocNativePDF
@testable import NativePDFSpecimens

@Suite("Native page and column flow")
struct PageFlowTests {
    private func parse(_ source: String) -> AdocDocument {
        AdocParser().parse(text: source, xadOptions: .init(enabled: true))
    }

    @Test
    func xadMasterUsesPhysicalUnitsAndOrientation() throws {
        let document = parse("""
        = Example
        :page.masters: {"default":{"size":"A5 landscape","margins":{"top":"1in","right":"2cm","bottom":"20mm","left":"12pt"},"duplex":false}}

        Text.
        """)
        let geometry = try PageGeometry.resolve(document, columns: 2, columnGap: 18)
        #expect(geometry.width == 595.28)
        #expect(geometry.height == 419.53)
        #expect(geometry.top == 72)
        #expect(abs(geometry.right - 72 * 2 / 2.54) < 0.00001)
        #expect(abs(geometry.bottom - 72 * 20 / 25.4) < 0.00001)
        #expect(geometry.left == 12)
    }

    @Test(arguments: ["1em", "-3pt", "nanpt", "20", "infmm"])
    func invalidLengthsAreRejected(_ value: String) {
        #expect(throws: NativePDFError.self) { try PageGeometry.points(value) }
    }

    @Test(arguments: [
        #"{"default":{"size":"unknown"}}"#,
        #"{"default":{"margins":{"left":"300mm","right":"300mm"}}}"#,
        #"{"default":{"duplex":"yes"}}"#,
        #"{"default":{"margin":"20mm"}}"#,
        "{malformed}"
    ])
    func invalidMastersFailInsteadOfUsingDefaults(_ master: String) {
        #expect(throws: NativePDFError.self) {
            try PageGeometry.resolve(parse("= Example\n:page.masters: \(master)\n\nText."))
        }
    }

    @Test
    func unsetMasterUsesDefaultGeometry() throws {
        let geometry = try PageGeometry.resolve(AdocDocument(attributes: ["page.masters": nil]))
        #expect(geometry.width == 595.28)
        #expect(geometry.columns == 1)
    }

    @Test
    func impossibleRegionsAreRejectedBeforePagination() {
        for geometry in [PageGeometry(columns: 0), PageGeometry(columns: 2, columnGap: 1000),
                         PageGeometry(height: 180)] {
            #expect(throws: NativePDFError.self) { try geometry.validate() }
        }
    }

    @Test
    func threeLineParagraphMovesRatherThanLeavingASingleLineTail() throws {
        let blocks: [FlowBlock] = [
            .init(id: 0, kind: .paragraph, runs: [.init(text: "One\nTwo\nThree\nFour", style: .regular)]),
            .init(id: 1, kind: .paragraph, runs: [.init(text: "Five\nSix\nSeven", style: .regular)])
        ]
        let geometry = PageGeometry(width: 350, height: 162, left: 20, right: 20,
            top: 20, bottom: 20, columns: 2, columnGap: 20)
        let layout = try Paginator(fonts: FontCatalog()).layout(blocks, geometry: geometry)
        let paragraph = layout.lines.filter { $0.blockID == 1 }
        #expect(paragraph.count == 3)
        #expect(paragraph.allSatisfy { $0.page == 0 && $0.column == 1 })
    }

    @Test
    func unfitHeadingFailsInsteadOfOverflowingARegion() throws {
        let blocks = try makeBlocks("== " + String(repeating: "A very long heading ", count: 40))
        #expect(throws: NativePDFError.self) {
            try Paginator(fonts: FontCatalog()).layout(blocks,
                geometry: .init(width: 350, height: 240, left: 20, right: 20, top: 30, bottom: 30, columns: 2))
        }
    }

    @Test
    func explicitBreaksMoveToTheRequestedRegion() throws {
        let blocks = try makeBlocks("""
        pagebreak::[]

        First.

        columnbreak::[]

        columnbreak::[]

        Second.

        pagebreak::[]

        pagebreak::[]

        Third.

        pagebreak::[]
        """)
        let layout = try Paginator(fonts: FontCatalog()).layout(blocks, geometry: .init(columns: 2))
        #expect(layout.pageCount == 2)
        #expect(layout.lines.map(\.text) == ["First.", "Second.", "Third."])
        #expect(layout.lines.map(\.page) == [0, 0, 1])
        #expect(layout.lines.map(\.column) == [0, 1, 0])
    }

    @Test
    func longParagraphFlowsAcrossColumnsAndPagesWithoutSingleLineFragments() throws {
        let text = (1...240).map { "word\($0)" }.joined(separator: " ")
        let blocks = try makeBlocks(text)
        let geometry = PageGeometry(width: 350, height: 240, left: 20, right: 20,
            top: 30, bottom: 30, columns: 2, columnGap: 20)
        let layout = try Paginator(fonts: FontCatalog()).layout(blocks, geometry: geometry)
        #expect(layout.pageCount > 1)
        #expect(layout.lines.map(\.text).joined(separator: " ") == text)
        #expect(layout.lines.allSatisfy { $0.width <= layout.columnWidth + 0.00001 })
        #expect(layout.lines.allSatisfy { $0.x == layout.columnX($0.column) })
        let groups = Dictionary(grouping: layout.lines, by: { $0.page * 2 + $0.column })
        #expect(groups.values.allSatisfy { $0.count >= 2 })
        #expect(groups[0] != nil && groups[1] != nil && groups[2] != nil)
    }

    @Test
    func headingChainStaysWithTheFollowingParagraph() throws {
        let blocks = try makeBlocks("""
        Short introduction that takes some room in this small region. More introductory text fills a few lines.

        == Heading

        === Subheading

        The following paragraph needs enough room for at least its first two lines.
        """)
        let geometry = PageGeometry(width: 350, height: 260, left: 20, right: 20,
            top: 30, bottom: 30, columns: 2, columnGap: 20)
        let layout = try Paginator(fonts: FontCatalog()).layout(blocks, geometry: geometry)
        let headings = layout.lines.filter { blocks[$0.blockID].kind == .heading }
        let paragraph = try #require(layout.lines.first { $0.blockID == blocks.last?.id })
        #expect(headings.allSatisfy { $0.page == paragraph.page && $0.column == paragraph.column })
        #expect(paragraph.column == 1)
    }

    @Test
    func columnSpecimenPreservesContentAndFitsItsMaster() throws {
        let source = try String(contentsOf: NativePDFSpike.resource("column-specimen", extension: "adoc"), encoding: .utf8)
        let document = parse(source)
        let blocks = try SemanticFlow.blocks(from: document)
        let geometry = try PageGeometry.resolve(document, columns: 2, columnGap: 18)
        let layout = try Paginator(fonts: FontCatalog()).layout(blocks, geometry: geometry)
        #expect(layout.pageCount == 2)
        #expect(layout.lines.contains { $0.page == 1 && $0.column == 1 })
        for block in blocks where !block.kind.isBreak {
            let actual = layout.lines.filter { $0.blockID == block.id }.map(\.text).joined(separator: " ")
            #expect(actual == block.runs.map(\.text).joined())
        }
        #expect(layout.lines.allSatisfy { $0.width <= layout.columnWidth + 0.00001 })
        #expect(layout.lines.allSatisfy { $0.baseline < layout.height - layout.bottom })
    }
}
