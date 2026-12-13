// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore
import Testing
@testable import AsciiDocNativePDF
@testable import NativePDFSpecimens

@Suite("Native page-wide footnote sinks")
struct PageFootnoteTests {
    private let geometry = NativePDFPageGeometry(width: 520, height: 360, left: 20, right: 20, top: 20, bottom: 20, columns: 2, columnGap: 20)
    private func render(_ source: String, geometry: NativePDFPageGeometry? = nil, style: NativePDFStyle = .init(), passes: Int = 128, document: AdocDocument? = nil) throws -> PageLayout {
        let sink = try NativePDFNoteSink(expression: "sink(kind:\"footnote\",scope:\"page\")")
        let result = try NativePDFRenderer(options: .init(style: style, pageGeometry: geometry ?? self.geometry,
            noteSink: sink, maximumPageNotePasses: passes)).render(document ?? AdocParser().parse(text: source, xadOptions: .init(enabled: true)),
                sourceURL: NativePDFSpike.resource("image-specimen", extension: "adoc"))
        let layout = try JSONDecoder().decode(PageLayout.self, from: result.layoutJSON)
        #expect(Set(layout.lines.map(\.page) + layout.images.map(\.page)) == Set(0..<layout.pageCount))
        for area in layout.pageFootnoteAreas {
            #expect(area.x == layout.left && area.width == layout.contentWidth)
            #expect(abs(area.top + area.height - layout.height + layout.bottom) < 0.00001)
            let body = layout.lines.filter { $0.page == area.page && $0.kind != .footnote }
            #expect(body.allSatisfy { $0.baseline + $0.leading - $0.size <= area.top + 0.00001 })
            #expect(layout.images.filter { $0.page == area.page }.allSatisfy { $0.top + $0.height <= area.top + 0.00001 })
            #expect(layout.tableRows.filter { $0.page == area.page }.allSatisfy { $0.top + $0.height <= area.top + 0.00001 })
            let local = layout.lines.filter { $0.page == area.page && $0.kind != .footnote }.flatMap(\.runs).compactMap(\.footnote)
            #expect(Set(area.referenceIDs) == Set(local.map(\.occurrenceID)))
        }
        for note in layout.footnotes {
            #expect(note.spansColumns)
            #expect(note.lineIndices.allSatisfy { layout.lines[$0].spansColumns && layout.lines[$0].availableWidth + layout.lines[$0].indent == layout.contentWidth })
            for id in note.referenceIDs {
                let line = try #require(layout.lines.first { $0.runs.contains { $0.footnote?.occurrenceID == id } })
                #expect(line.page == note.page)
            }
        }
        let sources = Dictionary(uniqueKeysWithValues: layout.footnoteSources.map { ($0.id, $0) })
        for chain in Dictionary(grouping: layout.footnotes, by: \.sequenceID).values {
            let chain = chain.sorted { $0.sourceStart < $1.sourceStart }
            #expect(chain.first?.sourceStart == 0)
            #expect(chain.last?.sourceEnd == sources[chain[0].id]?.lines.count)
            for (index, note) in chain.enumerated() {
                if index > 0 { #expect(chain[index - 1].sourceEnd == note.sourceStart) }
                #expect(note.continuesFromPrevious == (index > 0))
                #expect(note.continuesOnNext == (index + 1 < chain.count))
            }
        }
        return layout
    }

    @Test
    func bothColumnsShareOneFullWidthBodyForANamedNote() throws {
        let layout = try render("""
        First footnote:shared[A *bold* shared note with _emphasis_ and `code`, long enough to extend beyond the measure of either body column and demonstrate full-width wrapping.].

        columnbreak::[]

        Second footnote:shared[] and anonymous footnote:[Another note.].
        """)
        #expect(layout.pageCount == 1 && layout.pageFootnoteAreas.count == 1)
        #expect(layout.footnotes.count == 2 && layout.footnotes[0].referenceIDs.count == 2)
        #expect(layout.lines.filter { $0.kind == .footnote }.contains { $0.width > layout.columnWidth })
        #expect(Set(layout.lines.filter { $0.kind == .paragraph }.map(\.column)) == [0, 1])
    }

    @Test
    func aLateSecondColumnReferenceReflowsEarlierColumnContent() throws {
        let preface = String(repeating: "Measured body prose fills the reading flow before the later reference. ", count: 15)
        let note = String(repeating: "Supporting evidence is measured across the complete page width. ", count: 8)
        let layout = try render(preface + "\n\nLate reference footnote:[" + note + "]. More body prose follows to preserve a complete paragraph fragment.")
        let source = preface + "\n\nLate reference footnote:[" + note + "]. More body prose follows to preserve a complete paragraph fragment."
        let columnResult = try NativePDFRenderer(options: .init(pageGeometry: geometry)).render(AdocParser().parse(text: source))
        let columns = try JSONDecoder().decode(PageLayout.self, from: columnResult.layoutJSON)
        #expect(layout.pageNotePasses >= 2)
        #expect(layout.lines.filter { $0.page == 0 && $0.column == 0 && $0.kind == .paragraph }.count < columns.lines.filter { $0.page == 0 && $0.column == 0 && $0.kind == .paragraph }.count)
    }

    @Test
    func anEvictedReferenceDoesNotLeaveAReservationOrBlankPage() throws {
        let preface = AdocText(inlines: [.text((1...33).map { "Line \($0)." }.joined(separator: "\n"), span: nil)], span: nil)
        let note = String(repeating: "Supporting evidence fills the complete page measure. ", count: 8)
        let ending = AdocText(inlines: [.text("Late reference ", span: nil),
            .footnote(content: [.text(note, span: nil)], ref: nil, id: nil, span: nil),
            .text("\nMore body.", span: nil)], span: nil)
        let document = AdocDocument(blocks: [.paragraph(.init(text: preface)), .paragraph(.init(text: ending))])
        let layout = try render("", document: document)
        #expect(layout.pageNotePasses > 2)
        #expect(layout.pageCount == 2)
        #expect(layout.footnotes.first?.page == 1)
        #expect(!layout.pageFootnoteAreas.contains { $0.page == 0 })
    }

    @Test
    func continuationsUseTheWholePageAndFinishAfterTheBody() throws {
        let note = (1...140).map { "Evidence \($0) stays in order." }.joined(separator: " ")
        let layout = try render("Reference footnote:x[\(note)].\n\ncolumnbreak::[]\n\nReuse footnote:x[].")
        #expect(layout.pageCount > 2)
        #expect(layout.pageFootnoteAreas.contains { $0.noteOnly })
        #expect(layout.footnotes.filter { !$0.continuesFromPrevious }.count == 1)
        #expect(layout.footnotes[0].referenceIDs.count == 2)
        #expect(layout.footnotes.dropFirst().allSatisfy { $0.page > 0 })
    }

    @Test
    func tableRowsAndTallFiguresFitAboveThePageArea() throws {
        let layout = try render("""
        :imagesdir: Images

        [options=header]
        |===
        | Key
        | Cell footnote:[A table note.]
        |===

        columnbreak::[]

        .Caption footnote:[A figure note.]
        image::portrait.png[Portrait]
        """)
        #expect(layout.footnotes.count == 2)
        #expect(layout.images.count == 1 && layout.tableRows.count == 2)
    }

    @Test
    func contentsConvergeWithPageSinkReflowAndFormattedCounters() throws {
        let layout = try render("""
        = Contents
        :counters: {n:{within:"section",start:0,format:"Note {n}"}}
        :counter-map: {footnote:"n"}

        toc::[]

        == First

        Reference footnote:x[A named note.].

        columnbreak::[]

        Reuse footnote:x[].

        pagebreak::[]

        == Second

        Reference footnote:x[].
        """)
        #expect(layout.generation?.stabilized == true)
        #expect(layout.footnoteSources.map(\.numberLabel) == ["Note 0", "Note 0"])
        for entry in layout.generatedEntries {
            let target = try #require(layout.registeredObjects.first { $0.object.id == entry.objectID })
            #expect(entry.displayedPage == target.page + 1)
        }
    }

    @Test
    func aLargeFigureDoesNotPermanentlyRestrictALaterRowsNoteBudget() throws {
        let note = String(repeating: "Measured supporting evidence remains in order. ", count: 5)
        let layout = try render(":imagesdir: Images\n\n.Caption footnote:[Short note.]\nimage::portrait.png[Portrait]\n\ncolumnbreak::[]\n\n[options=header]\n|===\n| Header\n| Cell footnote:[\(note)]\n|===")
        #expect(layout.pageCount == 2)
        #expect(layout.footnotes.map(\.page) == [0, 1])
    }

    @Test
    func threeColumnsShareTheSamePageSink() throws {
        let source = "First footnote:x[A shared note across three body columns.].\n\ncolumnbreak::[]\n\nSecond footnote:x[].\n\ncolumnbreak::[]\n\nThird footnote:x[]."
        let layout = try render(source, geometry: .init(width: 620, height: 360, left: 20, right: 20, top: 20, bottom: 20, columns: 3, columnGap: 20))
        #expect(layout.pageCount == 1 && layout.footnotes.count == 1)
        #expect(layout.footnotes[0].referenceIDs.count == 3)
        #expect(Set(layout.lines.filter { $0.kind == .paragraph }.map(\.column)) == [0, 1, 2])
    }

    @Test
    func anImpossibleAtomicReferenceGroupFailsInsteadOfMovingForever() {
        let text = String(repeating: "Evidence stays in order. ", count: 7)
        #expect(throws: NativePDFError.self) {
            try render("A footnote:[\(text)] B footnote:[\(text)].", geometry:
                .init(width: 520, height: 160, left: 20, right: 20, top: 20, bottom: 20, columns: 2, columnGap: 20))
        }
    }

    @Test
    func fullFractionReservesEnoughBodySpaceAndPassesAreBounded() throws {
        var style = NativePDFStyle(); style.footnoteMaximumFraction = 1
        let body = String(repeating: "Supporting text stays with its reference. ", count: 50)
        let layout = try render("== Heading\n\nReference footnote:[\(body)].", style: style)
        #expect(layout.footnotes.first?.page == 0)
        #expect(throws: NativePDFError.self) { try render("Reference footnote:[A note.].", passes: 1) }
        #expect(throws: NativePDFError.self) { try render("Body.", passes: 0) }
    }
}
