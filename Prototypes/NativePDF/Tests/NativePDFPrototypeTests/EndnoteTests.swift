// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore
import Testing
@testable import AsciiDocNativePDF
@testable import NativePDFSpecimens

@Suite("Native PDF endnotes")
struct EndnoteTests {
    private func render(_ source: String, placement: NativePDFNotePlacement = .documentEndnotes,
                        geometry: NativePDFPageGeometry? = nil, style: NativePDFStyle = .init()) throws -> PageLayout {
        let document = AdocParser().parse(text: source, xadOptions: .init(enabled: true))
        let result = try NativePDFRenderer(options: .init(style: style, pageGeometry: geometry, notePlacement: placement))
            .render(document, sourceURL: NativePDFSpike.resource("image-specimen", extension: "adoc"))
        let layout = try JSONDecoder().decode(PageLayout.self, from: result.layoutJSON)
        #expect(layout.footnotes.isEmpty && layout.footnoteSources.isEmpty)
        let sources = Dictionary(uniqueKeysWithValues: layout.endnoteSources.map { ($0.blockID, $0) })
        var references: Set<String> = []
        for note in layout.endnotes {
            let rows = note.lineIndices.map { layout.lines[$0] }
            #expect(!rows.isEmpty && rows.allSatisfy { $0.kind == .endnote && $0.blockID == note.blockID })
            let label = try #require(rows.first?.runs.first)
            #expect(label.text == note.entry.label)
            #expect(label.link == .init(kind: .footnoteBacklink, value: note.entry.backlinkReferenceID))
            let actual = rows.enumerated().flatMap { index, row in index == 0 ? Array(row.runs.dropFirst()) : row.runs }
                .map(\.text).joined().filter { !$0.isWhitespace }
            let expected = sources[note.blockID]!.runs.map(\.text).joined().filter { !$0.isWhitespace }
            #expect(actual == expected)
            for id in note.entry.referenceIDs {
                #expect(references.insert(id).inserted)
                let destination = try #require(layout.noteDestinations.first { $0.id == id })
                #expect(destination.page == rows[0].page && destination.column == rows[0].column && destination.x == rows[0].x)
            }
        }
        let markers = layout.lines.flatMap(\.runs).compactMap(\.footnote)
        #expect(references == Set(markers.map(\.occurrenceID)))
        return layout
    }

    @Test
    func documentEndnotesDeduplicateNamedReferencesAndFollowTheBody() throws {
        let layout = try render("""
        = Endnotes

        First footnote:shared[] and anonymous footnote:[Another note.].

        == One

        Definition footnote:shared[A *bold* note with _emphasis_ and `code`.].

        == Two

        Last body paragraph with a repeated reference footnote:shared[].
        """)
        #expect(layout.endnotes.map { $0.entry.number } == [1, 2])
        #expect(layout.endnotes.map { $0.entry.referenceIDs.count } == [3, 1])
        #expect(Set(layout.endnotes.map { $0.entry.scopeID }) == ["document"])
        let first = try #require(layout.endnotes.first?.lineIndices.first)
        #expect(layout.lines[..<first].last { $0.kind == .paragraph }?.text.contains("Last body") == true)
        #expect(layout.bookmarks.map(\.title) == ["One", "Two"])
        #expect(layout.registeredObjects.map { $0.object.title } == ["One", "Two"])
        let styles = layout.endnotes[0].lineIndices.flatMap { layout.lines[$0].runs.map(\.style) }
        #expect(Set(styles) == [.regular, .bold, .italic, .code])
    }

    @Test
    func sectionScopesIncludeNestedSectionsAndKeepPreambleSeparate() throws {
        let layout = try render("""
        = Scoped notes

        Preamble footnote:x[].

        == First

        Definition footnote:x[The shared note.].

        === Nested

        Child footnote:[A nested section note.].

        == Second

        New footnote:[The final note.] followed by reuse footnote:x[].
        """, placement: .sectionEndnotes)
        #expect(layout.endnotes.map { $0.entry.number } == [1, 1, 2, 1, 3])
        #expect(Set(layout.endnotes.map { $0.entry.scopeID }).count == 3)
        #expect(layout.endnotes[0].entry.scopeID == "preamble")
        #expect(layout.endnotes[1].entry.scopeID == layout.endnotes[2].entry.scopeID)
        #expect(layout.endnotes.map { $0.entry.backlinkReferenceID } == ["reference-0", "reference-1", "reference-2", "reference-4", "reference-3"])
        let second = try #require(layout.lines.firstIndex { $0.kind == .heading && $0.text == "Second" })
        #expect(layout.endnotes[1].lineIndices.last! < second && layout.endnotes[2].lineIndices.last! < second)
        #expect(layout.endnotes[3].lineIndices.first! > second)
    }

    @Test
    func notesStayBeforeTrailingBreaksAndDoNotCreateEmptyGroups() throws {
        let layout = try render("""
        == First

        Reference footnote:[A note.].

        pagebreak::[]

        == Second

        No notes here.

        pagebreak::[]
        """, placement: .sectionEndnotes)
        #expect(layout.endnotes.count == 1)
        #expect(layout.lines.filter { $0.text == "Notes" && $0.kind == .heading }.count == 1)
        #expect(layout.lines[layout.endnotes[0].lineIndices[0]].page == 0)
        #expect(layout.lines.first { $0.text == "Second" }?.page == 1)
        #expect(layout.pageCount == 2)
        let empty = try render("Body without notes.")
        #expect(empty.endnotes.isEmpty && !empty.lines.contains { $0.text == "Notes" })
    }

    @Test
    func tableAndCaptionReferencesJoinTheSameSectionCollection() throws {
        let layout = try render("""
        :imagesdir: Images

        == Objects

        [options=header]
        |===
        | Key
        | Cell footnote:[A table note.]
        |===

        .Caption footnote:[A figure note.]
        image::badge.png[Badge,width=60]

        .Source footnote:[A listing note.]
        ----
        code
        ----
        """, placement: .sectionEndnotes)
        #expect(layout.endnotes.count == 3)
        #expect(Set(layout.endnotes.map { $0.entry.scopeID }).count == 1)
        #expect(layout.endnotes.map { $0.entry.number } == [1, 2, 3])
    }

    @Test
    func longEndnotesFlowAcrossColumnsAndPagesWithOneNumberAndBacklink() throws {
        let body = (1...140).map { "Evidence \($0) stays in order." }.joined(separator: " ")
        let layout = try render("Reference footnote:[\(body)].", geometry:
            .init(width: 440, height: 280, left: 20, right: 20, top: 20, bottom: 20, columns: 2, columnGap: 20))
        let note = try #require(layout.endnotes.first)
        let rows = note.lineIndices.map { layout.lines[$0] }
        #expect(layout.pageCount > 2)
        #expect(Set(rows.map { "\($0.page):\($0.column)" }).count > 3)
        #expect(rows.dropFirst().allSatisfy { $0.indent > rows[0].indent })
        #expect(rows.flatMap(\.runs).filter { $0.link?.kind == .footnoteBacklink }.count == 1)
        let regions = Dictionary(grouping: rows, by: { "\($0.page):\($0.column)" })
        #expect(regions.values.allSatisfy { $0.count >= 2 })
    }

    @Test
    func differentNumberWidthsShareAHangingTextEdge() throws {
        let source = (1...12).map { "Reference footnote:[Note \($0) with enough prose to wrap in a narrow region.]" }.joined(separator: "\n\n")
        let layout = try render(source, geometry: .init(width: 260, height: 380, left: 20, right: 20, top: 20, bottom: 20))
        var textEdges: [Double] = []
        let fonts = try FontCatalog()
        for note in layout.endnotes {
            let first = layout.lines[note.lineIndices[0]]
            let label = first.runs[0]
            let edge = first.indent + fonts.width([label], size: first.size)
            textEdges.append(edge)
            #expect(note.lineIndices.dropFirst().allSatisfy { abs(layout.lines[$0].indent - edge) < 0.00001 })
        }
        #expect((textEdges.max()! - textEdges.min()!) < 0.00001)
    }

    @Test
    func noteCanConsistOnlyOfAForwardCrossReference() throws {
        let layout = try render("Reference footnote:[xref:target[]].\n\n[[target]]\n== Target\n\nBody.")
        let note = try #require(layout.endnotes.first)
        #expect(note.lineIndices.flatMap { layout.lines[$0].runs }.contains { $0.text == "Target" && $0.link?.kind == .internalID })
    }

    @Test
    func sectionScopesDoNotDependOnOutlineDisplayAndUseTheConfiguredTextRole() throws {
        let source = "== First\n\nReference footnote:[First note.].\n\n== Second\n\nReference footnote:[Second note.]."
        var style = NativePDFStyle(); style[.endnote] = .init(size: 12, leading: 18, spaceAfter: 6)
        let result = try NativePDFRenderer(options: .init(style: style, sectionBookmarks: false, notePlacement: .sectionEndnotes))
            .render(AdocParser().parse(text: source))
        let layout = try JSONDecoder().decode(PageLayout.self, from: result.layoutJSON)
        #expect(layout.bookmarks.isEmpty)
        #expect(Set(layout.endnotes.map { $0.entry.scopeID }).count == 2)
        #expect(layout.lines.filter { $0.kind == .endnote }.allSatisfy { $0.size == 12 && $0.leading == 18 })
    }

    @Test
    func generatedListsConvergeWithoutCollectingSyntheticNoteHeadings() throws {
        let layout = try render("""
        = Contents
        :counters: {s:{format:"Section {n}"}}
        :counter-map: {heading:"s"}

        toc::[]

        == First

        Reference footnote:[A note.].

        pagebreak::[]

        == Second

        Body.
        """, placement: .sectionEndnotes)
        #expect(layout.registeredObjects.map { $0.object.label } == ["Section 1", "Section 2"])
        #expect(layout.generatedEntries.count == 2 && layout.generation?.stabilized == true)
        for entry in layout.generatedEntries {
            let target = try #require(layout.registeredObjects.first { $0.object.id == entry.objectID })
            #expect(entry.displayedPage == target.page + 1)
        }
    }
}
