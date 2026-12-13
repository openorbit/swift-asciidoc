// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore
import Testing
@testable import AsciiDocNativePDF
@testable import NativePDFSpecimens

@Suite("Native PDF footnotes")
struct FootnoteTests {
    private func render(_ source: String, geometry: NativePDFPageGeometry? = nil, columns: Int = 1) throws -> PageLayout {
        let document = AdocParser().parse(text: source, xadOptions: .init(enabled: true))
        let result = try NativePDFRenderer(options: .init(pageGeometry: geometry, columns: columns)).render(document,
            sourceURL: NativePDFSpike.resource("image-specimen", extension: "adoc"))
        let layout = try JSONDecoder().decode(PageLayout.self, from: result.layoutJSON)
        for note in layout.footnotes {
            #expect(note.top + note.height <= layout.height - layout.bottom + 0.00001)
            let refs = layout.lines.filter { $0.page == note.page && $0.column == note.column }
                .flatMap(\.runs).compactMap(\.footnote).filter { $0.noteID == note.id }
            #expect(Set(note.referenceIDs) == Set(refs.map(\.occurrenceID)))
            let body = layout.lines.filter { $0.page == note.page && $0.column == note.column && $0.kind != .footnote }
            #expect(body.allSatisfy { $0.baseline + $0.leading - $0.size <= note.separatorTop - 3 + 0.00001 })
        }
        return layout
    }

    @Test
    func forwardNamedReferencesShareOneBodyPerRegionAndKeepTheirNumber() throws {
        let layout = try render("""
        First footnote:shared[] and anonymous footnote:[Another note.].

        Definition footnote:shared[A *bold* note with _emphasis_ and `code`.].

        pagebreak::[]

        Repeated footnote:shared[].
        """)
        #expect(layout.footnotes.map(\.number) == [1, 2, 1])
        #expect(layout.footnotes.map { $0.referenceIDs.count } == [2, 1, 1])
        let styles = layout.footnotes[0].lineIndices.flatMap { layout.lines[$0].runs.map(\.style) }
        #expect(Set(styles) == Set([.regular, .bold, .italic, .code]))
        #expect(layout.links.filter { $0.target.kind == .footnote }.count == 4)
        #expect(layout.links.filter { $0.target.kind == .footnoteBacklink }.count == 3)
        #expect(layout.noteDestinations.count == 8)
    }

    @Test
    func referenceMovesWithItsNoteAndPreservesWidowRules() throws {
        let geometry = NativePDFPageGeometry(width: 260, height: 240, left: 20, right: 20, top: 20, bottom: 20)
        let preface = Array(repeating: "Prelude.", count: 5).joined(separator: "\n\n")
        let layout = try render(preface + "\n\nA reference footnote:[" + String(repeating: "A measured note. ", count: 5) + "] followed by enough prose for two lines.", geometry: geometry)
        #expect(layout.footnotes.count == 1)
        #expect(layout.footnotes[0].page == 1)
        let referenceLines = layout.lines.filter { $0.runs.contains { $0.footnote != nil } }
        #expect(referenceLines.count == 1 && referenceLines[0].page == 1)
        #expect(layout.lines.filter { $0.kind == .paragraph && $0.page == 1 }.count >= 2)
    }

    @Test
    func aLateReferenceOnlyReservesSpaceInItsOwnColumn() throws {
        let geometry = NativePDFPageGeometry(width: 500, height: 240, left: 20, right: 20, top: 20, bottom: 20, columns: 2, columnGap: 20)
        let source = (1...34).map { "Line \($0) has measured prose." }.joined(separator: "\n")
            + "\nThe reference footnote:[This note belongs to its reference column.] concludes the paragraph."
        let layout = try render(source, geometry: geometry)
        #expect(layout.footnotes.count == 1)
        #expect(layout.footnotes[0].column == 1)
        #expect(layout.footnotes[0].page == 1)
        #expect(layout.lines.filter { $0.page == 0 && $0.column == 0 }.count == 11)
        let note = layout.footnotes[0]
        #expect(abs(note.top + note.height - (layout.height - layout.bottom)) < 0.00001)
    }

    @Test
    func headingKeepIncludesTheFollowingReferencesNote() throws {
        let geometry = NativePDFPageGeometry(width: 300, height: 250, left: 20, right: 20, top: 20, bottom: 20)
        let layout = try render(Array(repeating: "Prelude.", count: 7).joined(separator: "\n") + "\n\n== Kept heading\n\nBody footnote:[" + String(repeating: "Note text. ", count: 7) + "] continues.", geometry: geometry)
        let heading = try #require(layout.lines.first { $0.kind == .heading })
        #expect(heading.page == 1)
        #expect(layout.footnotes[0].page == heading.page)
    }

    @Test
    func tableRowsAndImageCaptionsAdmitTheirOwnNotes() throws {
        let layout = try render("""
        :imagesdir: Images

        [cols="1,2",options=header]
        |===
        | Key | Value
        | Note | Cell footnote:[A table note.]
        |===

        .Caption footnote:[A figure note.]
        image::badge.png[Badge,width=80]
        """)
        #expect(layout.footnotes.count == 2)
        #expect(layout.lines.contains { $0.kind == .table && $0.runs.contains { $0.footnote != nil } })
        #expect(layout.lines.contains { $0.kind == .image && $0.runs.contains { $0.footnote != nil } })
    }

    @Test
    func notesCanContainLinksAndForwardCrossReferences() throws {
        let layout = try render("""
        Text footnote:[See https://example.com[site] and xref:target[].].

        [[target]]
        == Destination

        Body.
        """)
        let runs = layout.lines.filter { $0.kind == .footnote }.flatMap(\.runs)
        #expect(runs.contains { $0.text == "site" && $0.link?.kind == .uri })
        #expect(runs.contains { $0.text == "Destination" && $0.link?.kind == .internalID })
    }

    @Test
    func notesInCollectedHeadingsDoNotDuplicateTheirBodiesOrLeakIntoTitles() throws {
        let source = "toc::[]\n\n== Heading footnote:[Private note body.]\n\nBody."
        let layout = try render(source)
        #expect(layout.footnotes.count == 1)
        #expect(layout.registeredObjects.map { $0.object.title } == ["Heading "])
        #expect(layout.bookmarks.map(\.title) == ["Heading"])
        #expect(!layout.lines.filter { $0.kind == .generatedEntry }.contains { $0.text.contains("Private") })
    }

    @Test
    func aRowMovesWithItsNoteAndRepeatsHeaders() throws {
        let rows = (1...5).map { "| Row \($0) | Value" }.joined(separator: "\n")
        let layout = try render("[cols=\"1,2\",options=header]\n|===\n| Key | Value\n" + rows
            + "\n| Last | Reference footnote:[A note with the last row.]\n|===", geometry:
            .init(width: 300, height: 240, left: 20, right: 20, top: 20, bottom: 20))
        let note = try #require(layout.footnotes.first)
        #expect(note.page == 1)
        let final = try #require(layout.tableRows.last)
        #expect(final.page == note.page)
        #expect(layout.tableRows.contains { $0.repeatedHeader && $0.page == note.page })
    }

    @Test
    func tallImageReservesCaptionAndNoteBeforeScaling() throws {
        let layout = try render(":imagesdir: Images\n\n.Caption footnote:[This note reduces the figure's available height.]\nimage::portrait.png[Portrait]", geometry:
            .init(width: 300, height: 260, left: 20, right: 20, top: 20, bottom: 20))
        let image = try #require(layout.images.first)
        let note = try #require(layout.footnotes.first)
        #expect(layout.pageCount == 1)
        #expect(image.top + image.height + image.captionHeight + 6 <= note.separatorTop - 3 + 0.00001)
    }

    @Test
    func doubleDigitMarkersAreAtomicEvenWhenAnOversizedWordSplits() throws {
        let source = (1...10).map { "Note footnote:[Body \($0).]" }.joined(separator: " ")
        let layout = try render(source, geometry: .init(width: 230, height: 400, left: 20, right: 20, top: 20, bottom: 20))
        let markers = layout.lines.flatMap(\.runs).filter { $0.footnote != nil }
        #expect(markers.map(\.text) == (1...10).map(String.init))
        let fonts = try FontCatalog()
        let ref = FootnoteReference(noteID: "10", occurrenceID: "atomic", number: 10)
        let lines = try LineBreaker(fonts: fonts).wrap([.init(text: String(repeating: "m", count: 40), style: .regular),
            .init(text: "10", style: .regular, footnote: ref)], size: 12, width: 48)
        #expect(lines.flatMap { $0 }.filter { $0.footnote != nil }.map(\.text) == ["10"])
    }

    @Test(arguments: ["footnote:missing[]", "footnote:[]", "footnote:[ ]", "footnote:x[One.] footnote:x[Two.]", "footnote:[Outer footnote:[Inner.].]"])
    func invalidNotesFailExplicitly(_ source: String) {
        #expect(throws: NativePDFError.self) { try render(source) }
    }

    @Test
    func oversizedNotesAndRepeatedHeaderNotesFail() {
        #expect(throws: NativePDFError.self) {
            try render("Reference footnote:[" + String(repeating: "This note cannot fit. ", count: 100) + "]", geometry:
                .init(width: 220, height: 220, left: 20, right: 20, top: 20, bottom: 20))
        }
        #expect(throws: NativePDFError.self) {
            try render("[options=header]\n|===\n| Heading footnote:[No repeated notes.]\n| Body\n|===")
        }
    }
}
