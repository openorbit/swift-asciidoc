// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore
import Testing
@testable import AsciiDocNativePDF
@testable import NativePDFSpecimens

@Suite("Native PDF note continuation")
struct NoteContinuationTests {
    private let small = NativePDFPageGeometry(width: 260, height: 280, left: 20, right: 20, top: 20, bottom: 20)
    private var longNote: String { (1...65).map { "Evidence \($0) is preserved in source order." }.joined(separator: " ") }

    private func render(_ source: String, geometry: NativePDFPageGeometry? = nil, style: NativePDFStyle = .init()) throws -> PageLayout {
        let document = AdocParser().parse(text: source, xadOptions: .init(enabled: true))
        let result = try NativePDFRenderer(options: .init(style: style, pageGeometry: geometry ?? small)).render(document,
            sourceURL: NativePDFSpike.resource("image-specimen", extension: "adoc"))
        let layout = try JSONDecoder().decode(PageLayout.self, from: result.layoutJSON)
        let sources = Dictionary(uniqueKeysWithValues: layout.footnoteSources.map { ($0.id, $0) })
        for chain in Dictionary(grouping: layout.footnotes, by: \.sequenceID).values {
            let chain = chain.sorted { $0.sourceStart < $1.sourceStart }
            #expect(chain.first?.sourceStart == 0)
            #expect(chain.last?.sourceEnd == sources[chain[0].id]?.lines.count)
            for (index, fragment) in chain.enumerated() {
                #expect(fragment.continuesFromPrevious == (index > 0))
                #expect(fragment.continuesOnNext == (index < chain.count - 1))
                #expect((fragment.continuationLineIndex != nil) == (index > 0))
                #expect(fragment.lineIndices.count == fragment.sourceEnd - fragment.sourceStart)
                if chain.count > 1 { #expect(fragment.lineIndices.count >= 2) }
                if index > 0 { #expect(chain[index - 1].sourceEnd == fragment.sourceStart) }
                let expected = Array(sources[fragment.id]!.lines[fragment.sourceStart..<fragment.sourceEnd])
                let actual = fragment.lineIndices.enumerated().map { index, lineIndex -> [StyledRun] in
                    let runs = layout.lines[lineIndex].runs
                    return fragment.sourceStart == 0 && index == 0 ? Array(runs.dropFirst()) : runs
                }
                #expect(actual == expected)
            }
        }
        for note in layout.footnotes {
            let body = layout.lines.filter { $0.page == note.page && $0.column == note.column && $0.kind != .footnote }
            #expect(body.allSatisfy { $0.baseline + $0.leading - $0.size <= note.separatorTop - 3 + 0.00001 })
            for id in note.referenceIDs {
                let line = try #require(body.first { $0.runs.contains { $0.footnote?.occurrenceID == id } })
                #expect(line.page == note.page && line.column == note.column)
            }
        }
        return layout
    }

    @Test
    func oversizedFinalNoteDrainsIntoNoteOnlyPagesWithoutLosingLines() throws {
        let layout = try render("Reference footnote:[\(longNote)].")
        let source = layout.footnoteSources[0].lines.flatMap { $0 }.map(\.text).joined(separator: " ")
        #expect(source.split(whereSeparator: \.isWhitespace).joined(separator: " ") == longNote)
        #expect(layout.pageCount > 3)
        #expect(layout.footnotes.first?.page == 0)
        #expect(layout.footnotes.dropFirst().allSatisfy { $0.referenceIDs.isEmpty })
        #expect(layout.lines.filter { $0.page > 0 }.allSatisfy { $0.kind == .footnote })
        #expect(layout.footnotes[1].height > 0.4 * (small.height - small.top - small.bottom))
    }

    @Test
    func continuationSharesColumnsWithBodyAndActiveNamedReuseDoesNotRestart() throws {
        let geometry = NativePDFPageGeometry(width: 520, height: 300, left: 20, right: 20, top: 20, bottom: 20, columns: 2, columnGap: 20)
        let source = "Reference footnote:shared[\(longNote)].\n\ncolumnbreak::[]\n\nAgain footnote:shared[].\n\n"
            + String(repeating: "Ordinary body text continues across the available body regions. ", count: 40)
        let layout = try render(source, geometry: geometry)
        #expect(Set(layout.footnotes.map(\.sequenceID)).count == 1)
        #expect(layout.footnotes.contains { $0.column == 1 && $0.continuesFromPrevious && !$0.referenceIDs.isEmpty })
        let bodyRegions = Set(layout.lines.filter { $0.kind != .footnote }.map { "\($0.page):\($0.column)" })
        #expect(layout.footnotes.filter { bodyRegions.contains("\($0.page):\($0.column)") }.count >= 2)
    }

    @Test
    func multipleLongNotesOnOneLineKeepTheirFirstFragmentsAndQueueOrder() throws {
        var style = NativePDFStyle(); style.footnoteMaximumFraction = 0.6
        let layout = try render("A footnote:[\(longNote)] B footnote:[\(longNote)].", style: style)
        #expect(layout.footnotes.prefix(2).map(\.id) == ["1", "2"])
        #expect(layout.footnotes.prefix(2).allSatisfy { $0.page == 0 && !$0.continuesFromPrevious })
        #expect(layout.footnotes.contains { $0.continuesFromPrevious })
    }

    @Test
    func notesRemainLinkedWhenAContinuationContainsAnExternalLink() throws {
        let layout = try render("Reference footnote:[\(longNote) https://example.com[Last source]].")
        let link = try #require(layout.links.first { $0.target.kind == .uri })
        #expect(link.page > 0)
        #expect(layout.links.filter { $0.target.kind == .footnoteBacklink }.allSatisfy { $0.target.value == "reference-0" })
    }

    @Test
    func repeatedNamedNoteRestartsOnlyAfterItsPreviousChainCompletes() throws {
        let short = "This note stays local."
        let layout = try render("First footnote:x[\(short)].\n\npagebreak::[]\n\nAgain footnote:x[].")
        #expect(layout.footnotes.map(\.number) == [1, 1])
        #expect(Set(layout.footnotes.map(\.sequenceID)).count == 2)
        #expect(layout.footnotes.allSatisfy { !$0.continuesFromPrevious && !$0.continuesOnNext })
    }

    @Test
    func generatedListsConvergeWithNoteOnlyPages() throws {
        let source = "toc::[]\n\n== First\n\nReference footnote:[\(longNote)].\n\npagebreak::[]\n\n== Second\n\nBody."
        let layout = try render(source)
        #expect(layout.generation?.stabilized == true)
        for entry in layout.generatedEntries {
            let target = try #require(layout.registeredObjects.first { $0.object.id == entry.objectID })
            #expect(entry.displayedPage == target.page + 1)
        }
    }

    @Test
    func narrowContinuationLabelsFitAndTinyUnusableRegionsFail() throws {
        let layout = try render("Ref footnote:[\(longNote)].", geometry:
            .init(width: 90, height: 300, left: 20, right: 20, top: 20, bottom: 20))
        #expect(layout.footnotes.dropFirst().contains { note in
            note.continuationLineIndex.map { layout.lines[$0].text.contains("cont.") } ?? false
        })
        #expect(layout.lines.allSatisfy { $0.width <= $0.availableWidth + 0.00001 })
        var style = NativePDFStyle(); style[.footnote] = .init(size: 60, leading: 80); style.footnoteMaximumFraction = 1
        #expect(throws: NativePDFError.self) { try render("Reference footnote:[\(longNote)].", style: style) }
    }

    @Test
    func fullFractionStillLeavesRoomForTheReference() throws {
        var style = NativePDFStyle(); style.footnoteMaximumFraction = 1
        let layout = try render("Reference footnote:[\(longNote)].", style: style)
        #expect(layout.footnotes.first?.page == 0)
        #expect(layout.footnotes.count > 1)
    }

    @Test
    func threeLineReferenceGroupFitsAtTheMaximumFraction() throws {
        var style = NativePDFStyle(); style.footnoteMaximumFraction = 1
        let note = Array(repeating: "A measured line.", count: 16).joined(separator: "\n")
        let text = AdocText(inlines: [.text("One.\nTwo.\nReference ", span: nil),
            .footnote(content: [.text(note, span: nil)], ref: nil, id: nil, span: nil)], span: nil)
        let document = AdocDocument(blocks: [.paragraph(.init(text: text))])
        let result = try NativePDFRenderer(options: .init(style: style, pageGeometry: small)).render(document)
        let layout = try JSONDecoder().decode(PageLayout.self, from: result.layoutJSON)
        #expect(layout.lines.filter { $0.page == 0 && $0.kind == .paragraph }.count == 3)
        #expect(layout.footnotes.first?.page == 0)
        #expect(layout.footnotes.count == 2)
    }

    @Test(arguments: ["listing", "table", "image"])
    func captionAndTableReferencesKeepTheirFirstFragment(_ kind: String) throws {
        let source: String
        switch kind {
        case "listing": source = ".Caption footnote:[\(longNote)]\n----\ncode\n----"
        case "table": source = "[options=header]\n|===\n| Header\n| Cell footnote:[\(longNote)]\n|==="
        default: source = ":imagesdir: Images\n\n.Caption footnote:[\(longNote)]\nimage::portrait.png[Portrait]"
        }
        let layout = try render(source)
        #expect(layout.footnotes.first?.page == 0)
        #expect(layout.footnotes.count > 1)
    }

    @Test(arguments: [0.0, -0.1, 1.1, Double.nan, Double.infinity])
    func invalidFractionFails(_ value: Double) {
        var style = NativePDFStyle(); style.footnoteMaximumFraction = value
        #expect(throws: NativePDFError.self) { try render("Body.", style: style) }
    }
}
