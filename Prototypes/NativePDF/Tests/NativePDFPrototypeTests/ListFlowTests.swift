import Foundation
import AsciiDocCore
import Testing
@testable import AsciiDocNativePDF
@testable import NativePDFSpecimens

@Suite("Native list flow")
struct ListFlowTests {
    @Test
    func nestedListsAndContinuationsRetainHierarchyAndStyles() throws {
        let blocks = try makeBlocks("""
        [start=8]
        . Parent with *emphasis*.
        +
        Continuation paragraph.
        ** Child one.
        ** Child two.
        . Sibling.

        Outside the list.
        """)
        #expect(blocks.compactMap(\.marker) == ["8.", "•", "•", "9."])
        #expect(blocks.map { $0.listPath.count } == [1, 1, 2, 2, 1, 0])
        #expect(blocks[0].listItemID == blocks[1].listItemID)
        #expect(blocks[0].listItemID != blocks[2].listItemID)
        #expect(blocks[0].runs.contains { $0.style == .bold })
        #expect(blocks.last?.listItemID == nil)
    }

    @Test
    func gutterFitsTheWidestSiblingAndRightAlignsMarkers() throws {
        let source = "[start=98]\n" + (0..<5).map { ". Entry \($0) with enough words to wrap onto another line in a narrow region." }.joined(separator: "\n")
        let fonts = try FontCatalog()
        let layout = try Paginator(fonts: fonts).layout(makeBlocks(source),
            geometry: .init(width: 350, height: 600, left: 20, right: 20, top: 30, bottom: 30, columns: 2))
        let markers = layout.lines.compactMap(\.marker)
        #expect(markers.map(\.text) == ["98.", "99.", "100.", "101.", "102."])
        #expect(Set(layout.lines.map(\.indent)).count == 1)
        #expect(markers.first!.width < markers.last!.width)
        for line in layout.lines {
            #expect(line.width <= line.availableWidth + 0.00001)
            #expect(abs(line.x - layout.columnX(line.column) - line.indent) < 0.00001)
            if let marker = line.marker {
                #expect(abs(marker.x + marker.width + 8 - line.x) < 0.00001)
                #expect(marker.x >= layout.columnX(line.column) - 0.00001)
            }
        }
    }

    @Test
    func longItemCrossesColumnsAndPagesWithOneMarker() throws {
        let text = (1...240).map { "word\($0)" }.joined(separator: " ")
        let blocks = try makeBlocks("* " + text + "\n* Last item.")
        let layout = try Paginator(fonts: FontCatalog()).layout(blocks,
            geometry: .init(width: 400, height: 240, left: 20, right: 20, top: 30, bottom: 30, columns: 2))
        let principal = layout.lines.filter { $0.blockID == blocks[0].id }
        #expect(layout.pageCount > 1)
        #expect(principal.map(\.text).joined(separator: " ") == text)
        #expect(principal.filter { $0.marker != nil }.count == 1)
        #expect(principal.first?.marker != nil)
        let fragments = Dictionary(grouping: principal, by: { $0.page * 2 + $0.column })
        #expect(fragments[0] != nil && fragments[1] != nil && fragments[2] != nil)
        #expect(fragments.values.allSatisfy { $0.count >= 2 })
        #expect(Set(principal.map(\.indent)).count == 1)
    }

    @Test
    func shortParentKeepsItsMarkerWithTheStartOfItsChild() throws {
        let prefix = FlowBlock(id: -1, kind: .paragraph,
            runs: [.init(text: "One\nTwo\nThree\nFour", style: .regular)])
        let blocks = try makeBlocks("* Parent.\n** A child with enough words to need more than one line.")
        let layout = try Paginator(fonts: FontCatalog()).layout([prefix] + blocks,
            geometry: .init(width: 350, height: 162, left: 20, right: 20, top: 20, bottom: 20, columns: 2))
        let parent = try #require(layout.lines.first { $0.blockID == blocks[0].id })
        let child = try #require(layout.lines.first { $0.blockID == blocks[1].id })
        #expect(parent.column == 1 && child.column == 1)
        #expect(parent.page == child.page)
        #expect(parent.marker?.text == "•")
        #expect(child.indent > parent.indent)
    }

    @Test
    func openContinuationKeepsItsParagraphsInTheItem() throws {
        let blocks = try makeBlocks("""
        * Principal.
        +
        --
        First continuation.

        Second continuation.
        --
        * Sibling.
        """)
        #expect(blocks.count == 4)
        #expect(blocks.compactMap(\.marker) == ["•", "•"])
        #expect(blocks[0].listItemID == blocks[1].listItemID)
        #expect(blocks[1].listItemID == blocks[2].listItemID)
        let layout = try Paginator(fonts: FontCatalog()).layout(blocks)
        #expect(Set(layout.lines.map(\.indent)).count == 1)
        #expect(layout.lines.compactMap(\.marker).count == 2)
    }

    @Test(arguments: ["0", "-1", "bad", "9223372036854775807"])
    func invalidNumberingFails(_ start: String) {
        #expect(throws: NativePDFError.self) { try makeBlocks("[start=\(start)]\n. First.\n. Second.") }
    }

    @Test
    func unsupportedListFeaturesFailExplicitly() {
        #expect(throws: NativePDFError.self) { try makeBlocks("[loweralpha]\n. First.") }
        #expect(throws: NativePDFError.self) { try makeBlocks("<1> Callout.") }
        #expect(throws: NativePDFError.self) { try makeBlocks("* Principal.\n+\n____\nUnsupported quote.\n____") }
    }

    @Test
    func excessiveNestingFailsBeforePagination() throws {
        var list = AdocList(kind: .unordered(marker: "*"), items: [.init(marker: "*", principal: .init(plain: "Leaf."))])
        for _ in 0..<12 {
            list = .init(kind: .unordered(marker: "*"), items: [.init(marker: "*", principal: .init(plain: "Parent."), blocks: [.list(list)])])
        }
        let blocks = try SemanticFlow.blocks(from: .init(blocks: [.list(list)]))
        #expect(throws: NativePDFError.self) {
            try Paginator(fonts: FontCatalog()).layout(blocks, geometry: .init(columns: 2))
        }
    }

    @Test
    func mixedSpecimenRetainsEveryItemAcrossItsRegions() throws {
        let source = try String(contentsOf: NativePDFSpike.resource("list-specimen", extension: "adoc"), encoding: .utf8)
        let document = AdocParser().parse(text: source, xadOptions: .init(enabled: true))
        let blocks = try SemanticFlow.blocks(from: document)
        let geometry = try PageGeometry.resolve(document, columns: 2, columnGap: 24)
        let layout = try Paginator(fonts: FontCatalog()).layout(blocks, geometry: geometry)
        #expect(layout.pageCount == 2)
        #expect(Set(layout.lines.map { $0.page * 2 + $0.column }).count == 4)
        #expect(layout.lines.map(\.listDepth).max() == 3)
        #expect(layout.lines.compactMap(\.marker).count == blocks.compactMap(\.marker).count)
        for block in blocks where !block.kind.isBreak {
            let lines = layout.lines.filter { $0.blockID == block.id }
            #expect(lines.map(\.text).joined(separator: " ") == block.runs.map(\.text).joined())
            #expect(lines.allSatisfy { $0.width <= $0.availableWidth + 0.00001 })
            if block.marker != nil { #expect(lines.first?.marker != nil) }
            #expect(lines.dropFirst().allSatisfy { $0.marker == nil })
        }
        let travelling = try #require(blocks.first { $0.runs.map(\.text).joined().hasPrefix("The next item is deliberately long.") })
        let principal = layout.lines.filter { $0.blockID == travelling.id }
        #expect(Set(principal.map(\.page)).count == 2)
        #expect(principal.compactMap(\.marker).count == 1)
    }
}
