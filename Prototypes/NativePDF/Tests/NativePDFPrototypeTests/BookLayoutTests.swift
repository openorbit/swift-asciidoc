import Foundation
import AsciiDocCore
import Testing
@testable import AsciiDocNativePDF
@testable import NativePDFSpecimens

@Suite("Native front matter and chapter starts")
struct BookLayoutTests {
    private let source = """
    = A small book

    toc::[]

    [[preface]]
    == Preface

    Introductory text.

    [[body]]
    == First chapter

    First body text.

    [[nested]]
    === A nested section

    More body text.

    [[second]]
    == Second chapter

    Final body text.
    """

    private func render(_ source: String, options: NativePDFOptions) throws -> PageLayout {
        let document = AdocParser().parse(text: source, xadOptions: .init(enabled: true))
        let result = try NativePDFRenderer(options: options).render(document,
            sourceURL: NativePDFSpike.resource("image-specimen", extension: "adoc"))
        return try JSONDecoder().decode(PageLayout.self, from: result.layoutJSON)
    }

    private func destination(_ id: String, _ layout: PageLayout) throws -> PositionedDestination {
        try #require(layout.destinations.first { $0.id == id })
    }

    private func checkContents(_ layout: PageLayout) throws {
        #expect(layout.generation?.stabilized == true)
        for entry in layout.generatedEntries {
            let object = try #require(layout.registeredObjects.first { $0.object.id == entry.objectID })
            #expect(entry.displayedPage == object.page + 1)
            #expect(entry.displayedLabel == layout.pageLabels[object.page])
            #expect(layout.lines[entry.numberLineIndex].text == entry.displayedLabel)
            #expect(!layout.blankPages.contains(object.page))
        }
    }

    @Test
    func rectoOpeningsCountBlankPagesInEachSequenceAndKeepNavigation() throws {
        let layout = try render(source, options: .init(
            pageGeometry: .init(left: 70, right: 40, duplex: true),
            decoration: .init(running: .init(header: "{section}", footer: "{page}")),
            bookLayout: .init(bodyStartID: "body", chapterStarts: .recto)))
        #expect(layout.pageCount == 5)
        #expect(layout.blankPages == [1, 3])
        #expect(layout.pageLabels == ["i", "ii", "1", "2", "3"])
        #expect(layout.pageFrames.map(\.sequence) == ["frontMatter", "frontMatter", "body", "body", "body"])
        #expect(layout.pageSequences.map(\.startPage) == [0, 2])
        #expect(layout.pageSequences.map(\.pageCount) == [2, 3])
        #expect(try destination("preface", layout).page == 0)
        #expect(try destination("body", layout).page == 2)
        #expect(try destination("nested", layout).page == 2)
        #expect(try destination("second", layout).page == 4)
        #expect(layout.runningText.allSatisfy { !layout.blankPages.contains($0.page) })
        #expect(layout.pageFrames.filter(\.isBlank).map(\.page) == layout.blankPages)
        #expect(layout.lines.allSatisfy { !layout.blankPages.contains($0.page) })
        #expect(layout.bookmarks.filter { $0.title.hasSuffix("chapter") }.map(\.page) == [2, 4])
        try checkContents(layout)
    }

    @Test(arguments: [NativePDFBookLayout.ChapterStart.page, .flow])
    func rectoAlignmentIsOptionalAndBodyAlwaysStartsOnANewPage(_ starts: NativePDFBookLayout.ChapterStart) throws {
        let layout = try render(source, options: .init(bookLayout: .init(bodyStartID: "body", chapterStarts: starts)))
        #expect(layout.blankPages.isEmpty)
        #expect(try destination("body", layout).page == 1)
        #expect(try destination("second", layout).page == (starts == .page ? 2 : 1))
        #expect(layout.pageLabels == (starts == .page ? ["i", "1", "2"] : ["i", "1"]))
        try checkContents(layout)
    }

    @Test
    func authoredBreaksCoalesceAndBodyCanStartWithoutFrontMatter() throws {
        let layout = try render("""
        pagebreak::[]

        [[body]]
        == First

        Text.

        pagebreak::[]

        pagebreak::[]

        [[second]]
        == Second

        Text.

        pagebreak::[]
        """, options: .init(bookLayout: .init(bodyStartID: "body", chapterStarts: .recto)))
        #expect(layout.pageCount == 3 && layout.blankPages == [1])
        #expect(layout.pageLabels == ["1", "2", "3"])
        #expect(layout.pageSequences.map(\.name) == ["body"])
        #expect(try destination("body", layout).page == 0)
        #expect(try destination("second", layout).page == 2)
    }

    @Test
    func customNumberingAndRunningTemplatesUseFinalSequences() throws {
        let layout = try render(source, options: .init(
            decoration: .init(running: .init(footer: "{page} / {last-page} ({pages})")),
            pageNumbering: .init(start: 10, format: "A-{n}"),
            bookLayout: .init(bodyStartID: "body", frontMatterNumbering: .init(style: .upperRoman, start: 7), chapterStarts: .recto)))
        #expect(layout.pageLabels == ["VII", "VIII", "A-10", "A-11", "A-12"])
        #expect(layout.runningText.map(\.text) == ["VII / A-12 (5)", "A-10 / A-12 (5)", "A-12 / A-12 (5)"])
        try checkContents(layout)
    }

    @Test
    func rectoPolicyDoesNotInsertAPageWhenTheNextChapterAlreadyHasCorrectParity() throws {
        let source = """
        [[body]]
        == First

        Recto body.

        pagebreak::[]

        Verso continuation.

        [[second]]
        == Second

        More body.
        """
        let layout = try render(source, options: .init(bookLayout: .init(bodyStartID: "body", chapterStarts: .recto)))
        #expect(layout.blankPages.isEmpty && layout.pageCount == 3)
        #expect(try destination("second", layout).page == 2)
    }

    @Test
    func longGeneratedContentsConvergeAcrossTheFrontMatterBoundary() throws {
        var source = "= Many chapters\n\ntoc::[]\n\n"
        for index in 1...14 {
            source += "[[c\(index)]]\n== Chapter \(index) with an extended title for wrapping\n\nBody text.\n\n"
        }
        let layout = try render(source, options: .init(
            pageGeometry: .init(width: 350, height: 360, left: 30, right: 30, top: 40, bottom: 40, duplex: true),
            bookLayout: .init(bodyStartID: "c1", chapterStarts: .recto)))
        let first = try destination("c1", layout)
        #expect(first.page >= 2 && first.page % 2 == 0)
        #expect(layout.pageLabels[first.page] == "1")
        #expect(layout.pageLabels[first.page - 1] != "1")
        #expect(layout.generatedEntries.count == 14)
        for id in (1...14).map({ "c\($0)" }) { #expect(try destination(id, layout).page % 2 == 0) }
        try checkContents(layout)
    }

    private func notes(_ placement: NativePDFNotePlacement = .footnotes, pageSink: Bool = false) throws {
        let note = String(repeating: "A lengthy note preserves every source line while chapters begin on recto pages. ", count: 100)
        let source = """
        = Notes in a book

        [[preface]]
        == Preface

        Preliminary reference footnote:[\(note)].

        [[body]]
        == Body

        A body reference footnote:[A shorter body note.].

        [[second]]
        == Second

        The last body paragraph.
        """
        let layout = try render(source, options: .init(
            pageGeometry: .init(width: 420, height: 420, left: 40, right: 25, top: 40, bottom: 40, columns: 2, duplex: true),
            notePlacement: placement, noteSink: pageSink ? .init(expression: "sink(kind:\"footnote\",scope:\"page\")") : nil,
            bookLayout: .init(bodyStartID: "body", chapterStarts: .recto)))
        for id in ["body", "second"] {
            let start = try destination(id, layout)
            #expect(start.page % 2 == 0 && start.column == 0)
        }
        let blanks = Set(layout.blankPages)
        #expect(layout.footnotes.allSatisfy { !blanks.contains($0.page) })
        #expect(layout.noteDestinations.allSatisfy { !blanks.contains($0.page) })
        #expect(layout.links.allSatisfy { !blanks.contains($0.page) })
        #expect(layout.pageFootnoteAreas.allSatisfy { !blanks.contains($0.page) })
        for source in layout.footnoteSources {
            let fragments = layout.footnotes.filter { $0.id == source.id }
            #expect(fragments.first?.sourceStart == 0)
            #expect(fragments.last?.sourceEnd == source.lines.count)
            for i in fragments.indices.dropFirst() { #expect(fragments[i-1].sourceEnd == fragments[i].sourceStart) }
            for fragment in fragments {
                #expect(fragment.lineIndices.allSatisfy { layout.lines[$0].page == fragment.page })
            }
        }
        for entry in layout.endnotes {
            #expect(entry.lineIndices.allSatisfy { !blanks.contains(layout.lines[$0].page) })
        }
    }

    @Test(arguments: NativePDFNotePlacement.allCases)
    func noteContinuationsAndCollectionsSurviveRectoPageInsertion(_ placement: NativePDFNotePlacement) throws {
        try notes(placement)
    }

    @Test
    func pageWideNotesAreLaidOutBeforeAlignmentPagesAreInserted() throws {
        try notes(pageSink: true)
    }

    @Test(arguments: ["missing", "nested", "paragraph", "", " body "])
    func invalidBodyBoundariesFailInsteadOfGuessing(_ id: String) {
        #expect(throws: NativePDFError.self) {
            try render(source + "\n\n[[paragraph]]\nA paragraph.", options: .init(bookLayout: .init(bodyStartID: id)))
        }
    }

    @Test
    func invalidFrontMatterPoliciesFailEvenWhenThereIsNoFrontMatter() {
        #expect(throws: NativePDFError.self) {
            try render("[[body]]\n== Body\n\nText.", options: .init(bookLayout: .init(bodyStartID: "body", frontMatterNumbering: .init(start: 0))))
        }
    }
}
