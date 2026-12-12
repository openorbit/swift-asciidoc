import Foundation
import AsciiDocCore
import Testing
@testable import AsciiDocNativePDF
@testable import NativePDFSpecimens

@Suite("Native verbatim flow")
struct VerbatimFlowTests {
    @Test
    func listingUsesRawTextAndRetainsSourceLanguageAndCaption() throws {
        let blocks = try makeBlocks("""
        .Example
        [source,swift]
        ----
            let value = "*stars* _underscores_ `ticks`"

        done
        ----
        """)
        #expect(blocks.map(\.kind) == [.caption, .listing])
        #expect(blocks[1].language == "swift")
        #expect(blocks[1].runs.count == 1)
        #expect(blocks[1].runs[0].style == .code)
        #expect(blocks[1].runs[0].text == "    let value = \"*stars* _underscores_ `ticks`\"\n\ndone")
    }

    @Test
    func spacesBlankLinesAndTabStopsSurvivePreparation() throws {
        let source = " first  \n\n\tlast \n"
        let blocks = try SemanticFlow.blocks(from: .init(blocks: [.listing(.init(text: .init(plain: source)))]))
        let layout = try Paginator(fonts: FontCatalog()).layout(blocks)
        #expect(layout.lines.map(\.text) == [" first  ", "", "    last ", ""])
        #expect(layout.lines.map(\.sourceLine) == [1, 2, 3, 4])
        #expect(layout.lines.map(\.sourceFragment) == [0, 0, 0, 0])
        #expect(try VerbatimBreaker.expandedLines("a\tb\tc\n\tend") == ["a   b   c", "    end"])
        #expect(try VerbatimBreaker.expandedLines("a\r\nb\rc") == ["a", "b", "c"])
    }

    @Test
    func longLinesBreakAtGraphemeBoundariesWithoutDiscardingSpaces() throws {
        let fonts = try FontCatalog()
        let text = "  " + String(repeating: "a\u{0301}", count: 40) + "  "
        let lines = try VerbatimBreaker(fonts: fonts).wrap(text, size: 9.2, width: 40)
        #expect(lines.count > 1)
        #expect(lines.map { $0.runs.map(\.text).joined() }.joined() == text)
        #expect(lines.map(\.sourceFragment) == Array(lines.indices).map { Optional($0) })
        #expect(lines.allSatisfy { fonts.width($0.runs, size: 9.2) <= 40 - $0.extraIndent + 0.00001 })
        #expect(lines.dropFirst().allSatisfy { $0.extraIndent == NativePDFStyle().verbatimContinuationInset })
        #expect(lines.flatMap(\.runs).allSatisfy {
            $0.text.unicodeScalars.first?.properties.generalCategory != .nonspacingMark
        })
    }

    @Test
    func wrappingPrefersWhitespaceWithoutTrimmingIt() throws {
        let text = "let value = someLongIdentifier + anotherValue"
        let lines = try VerbatimBreaker(fonts: FontCatalog()).wrap(text, size: 9.2, width: 90)
        #expect(lines.first?.runs.first?.text.last?.isWhitespace == true)
        #expect(lines.flatMap(\.runs).map(\.text).joined() == text)
    }

    @Test
    func longListingSplitsAcrossColumnsAndPagesWithPaddedFragments() throws {
        let source = (1...90).map { "    print(\"record \($0)\")" }.joined(separator: "\n")
        let blocks = try SemanticFlow.blocks(from: .init(blocks: [.listing(.init(text: .init(plain: source)))]))
        let geometry = PageGeometry(width: 350, height: 240, left: 20, right: 20, top: 30, bottom: 30, columns: 2)
        let layout = try Paginator(fonts: FontCatalog()).layout(blocks, geometry: geometry)
        #expect(layout.pageCount > 1)
        #expect(layout.verbatimFragments.count > 2)
        #expect(layout.verbatimFragments.first?.continuesFromPrevious == false)
        #expect(layout.verbatimFragments.last?.continuesOnNext == false)
        #expect(layout.verbatimFragments.dropFirst().allSatisfy { $0.continuesFromPrevious })
        #expect(layout.verbatimFragments.dropLast().allSatisfy { $0.continuesOnNext })
        for box in layout.verbatimFragments {
            #expect(box.top >= layout.top)
            #expect(box.top + box.height <= layout.height - layout.bottom + 0.00001)
            let lines = layout.lines.filter { $0.page == box.page && $0.column == box.column }
            #expect(lines.count >= 2)
            #expect(lines.allSatisfy { $0.x >= box.x + 8 && $0.x + $0.width <= box.x + box.width - 8 + 0.00001 })
        }
        let recovered = (1...90).map { number in
            layout.lines.filter { $0.sourceLine == number }.map(\.text).joined()
        }.joined(separator: "\n")
        #expect(recovered == source)
    }

    @Test
    func captionKeepsWithTheStartOfItsListing() throws {
        let prefix = FlowBlock(id: -1, kind: .paragraph, runs: [.init(text: "One\nTwo\nThree\nFour", style: .regular)])
        let blocks = try makeBlocks(".Caption\n----\none\ntwo\nthree\nfour\n----")
        let layout = try Paginator(fonts: FontCatalog()).layout([prefix] + blocks,
            geometry: .init(width: 350, height: 162, left: 20, right: 20, top: 20, bottom: 20, columns: 2))
        let caption = try #require(layout.lines.first { $0.kind == .caption })
        let code = try #require(layout.lines.first { $0.kind == .listing })
        #expect(caption.column == 1 && code.column == 1 && caption.page == code.page)
    }

    @Test
    func codeInAnItemInheritsItsListInsetAndRestoresItAfterwards() throws {
        let blocks = try makeBlocks("* Principal.\n+\n----\n  code  text\n----\n+\nContinuation.\n* Sibling.")
        let layout = try Paginator(fonts: FontCatalog()).layout(blocks)
        let parent = try #require(layout.lines.first { $0.marker != nil })
        let code = try #require(layout.lines.first { $0.kind == .listing })
        let continuation = try #require(layout.lines.first { $0.text == "Continuation." })
        #expect(parent.listItemID == code.listItemID && parent.listItemID == continuation.listItemID)
        #expect(code.indent == parent.indent + 8)
        #expect(continuation.indent == parent.indent)
        #expect(layout.lines.compactMap(\.marker).count == 2)
    }

    @Test
    func emptyLiteralProducesOneBlankRowAndAVisibleBox() throws {
        let blocks = try SemanticFlow.blocks(from: .init(blocks: [.literalBlock(.init(text: .init(plain: "")))]))
        let layout = try Paginator(fonts: FontCatalog()).layout(blocks)
        #expect(layout.lines.map(\.text) == [""])
        #expect(layout.verbatimFragments.count == 1)
        #expect(layout.verbatimFragments[0].height == 14 + 16)
    }

    @Test
    func unsupportedVerbatimOptionsAndControlsFailExplicitly() {
        #expect(throws: NativePDFError.self) { try makeBlocks("[source,swift,linenums]\n----\ntext\n----") }
        #expect(throws: NativePDFError.self) { try VerbatimBreaker.expandedLines("bad\u{0000}text") }
    }

    @Test
    func mixedSpecimenRetainsSourceAndKeepsBoxesInsideRegions() throws {
        let source = try String(contentsOf: NativePDFSpike.resource("verbatim-specimen", extension: "adoc"), encoding: .utf8)
        let document = AdocParser().parse(text: source, xadOptions: .init(enabled: true))
        let blocks = try SemanticFlow.blocks(from: document)
        let layout = try Paginator(fonts: FontCatalog()).layout(blocks,
            geometry: PageGeometry.resolve(document, columns: 2, columnGap: 24))
        #expect(layout.pageCount == 2)
        #expect(layout.verbatimSources.count == 3)
        #expect(layout.verbatimFragments.count >= 5)
        for item in layout.verbatimSources {
            let rows = layout.lines.filter { $0.blockID == item.blockID }
            for (index, expected) in item.expandedLines.enumerated() {
                #expect(rows.filter { $0.sourceLine == index + 1 }.map(\.text).joined() == expected)
            }
            #expect(rows.allSatisfy { $0.width <= $0.availableWidth + 0.00001 })
        }
        let listing = try #require(layout.verbatimSources.first)
        #expect(Set(layout.lines.filter { $0.blockID == listing.blockID }.map(\.page)).count == 2)
        #expect(layout.lines.contains { ($0.sourceFragment ?? 0) > 0 })
        #expect(layout.verbatimFragments.allSatisfy { $0.top + $0.height <= layout.height - layout.bottom + 0.00001 })
    }
}
