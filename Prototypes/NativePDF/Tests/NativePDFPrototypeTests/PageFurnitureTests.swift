import Foundation
import AsciiDocCore
import Testing
@testable import AsciiDocNativePDF
@testable import NativePDFSpecimens

@Suite("Native running text, page labels, and duplex")
struct PageFurnitureTests {
    private func render(_ source: String, options: NativePDFOptions = .init()) throws -> PageLayout {
        let document = AdocParser().parse(text: source, xadOptions: .init(enabled: true))
        let result = try NativePDFRenderer(options: options).render(document,
            sourceURL: NativePDFSpike.resource("image-specimen", extension: "adoc"))
        return try JSONDecoder().decode(PageLayout.self, from: result.layoutJSON)
    }

    @Test
    func contextChangesAtLeadingHeadingsAndCarriesMidPageChanges() throws {
        let layout = try render("""
        == First chapter

        Opening body.

        columnbreak::[]

        === Later section

        More body.

        pagebreak::[]

        Continued body.

        pagebreak::[]

        == Second chapter

        === Leading section

        Final body.
        """, options: .init(columns: 2, decoration: .init(running: .init(header: "{chapter} / {section}", footer: "{page} of {pages}")), sectionBookmarks: false))
        #expect(layout.pageFrames.map(\.chapter) == ["First chapter", "First chapter", "Second chapter"])
        #expect(layout.pageFrames.map(\.section) == ["First chapter", "Later section", "Leading section"])
        #expect(layout.bookmarks.isEmpty)
        #expect(layout.runningText.filter { $0.band == "header" }.map(\.text) == [
            "First chapter / First chapter", "First chapter / Later section", "Second chapter / Leading section"])
    }

    @Test
    func pageLabelsPropagateIntoGeneratedListsWithoutChangingPhysicalTargets() throws {
        let layout = try render("""
        = Labels

        toc::[]

        pagebreak::[]

        == First

        One.

        pagebreak::[]

        == Second

        Two.
        """, options: .init(pageNumbering: .init(style: .lowerRoman, start: 4, format: "p. {n}")))
        #expect(layout.pageLabels == ["p. iv", "p. v", "p. vi"])
        #expect(layout.generatedEntries.map(\.displayedLabel) == ["p. v", "p. vi"])
        #expect(layout.generatedEntries.map(\.displayedPage) == [2, 3])
        #expect(layout.generatedEntries.map { layout.lines[$0.numberLineIndex].text } == ["p. v", "p. vi"])
        #expect(layout.generation?.stabilized == true)
    }

    @Test
    func xadPageCounterAndRunningAttributesAreResolved() throws {
        let layout = try render("""
        = Document
        :counters: {page:{start:10,format:"Page {n}"}}
        :running.header: {document}
        :running.footer: {page} / {last-page}

        Body.
        """)
        #expect(layout.pageLabels == ["Page 10"])
        #expect(layout.runningText.map(\.text) == ["Document", "Page 10 / Page 10"])
    }

    @Test
    func sideOverridesAlignmentAndSuppressionUsePhysicalParity() throws {
        let layout = try render("One.\n\npagebreak::[]\n\nTwo.\n\npagebreak::[]\n\nThree.", options: .init(
            pageGeometry: .init(left: 80, right: 40, duplex: true),
            decoration: .init(running: .init(header: "Common", footer: "{page}", rectoHeader: "Recto",
                versoHeader: "Verso", headerAlignment: .inner, footerAlignment: .outer, suppressFirstPage: true)),
            pageNumbering: .init(start: 2)))
        #expect(layout.pageFrames.map(\.side) == ["recto", "verso", "recto"])
        #expect(layout.pageFrames.map(\.left) == [80, 40, 80])
        #expect(layout.runningText.filter { $0.band == "header" }.map(\.text) == ["Verso", "Recto"])
        let versoHeader = try #require(layout.runningText.first { $0.page == 1 && $0.band == "header" })
        let versoFooter = try #require(layout.runningText.first { $0.page == 1 && $0.band == "footer" })
        #expect(abs(versoHeader.x + versoHeader.width - (layout.width - 80)) < 0.00001)
        #expect(versoFooter.x == 40)
        #expect(layout.runningText.allSatisfy { $0.page != 0 })
    }

    @Test
    func duplexTranslationKeepsAllPaintAndNavigationCoordinatesTogether() throws {
        let source = """
        = Geometry
        :imagesdir: Images

        toc::[]

        pagebreak::[]

        [[chapter]]
        == A chapter

        * A list with <<chapter>> and footnote:[A page note.]

        columnbreak::[]

        image::badge.png[Badge,width=40]

        ----
        code
        ----

        |===
        | One | Two
        |===
        """
        let base = try render(source, options: .init(pageGeometry: .init(width: 760, left: 80, right: 40, columns: 2), noteSink: .init(expression: "sink(kind:\"footnote\",scope:\"page\")")))
        let mirrored = try render(source, options: .init(pageGeometry: .init(width: 760, left: 80, right: 40, columns: 2, duplex: true), noteSink: .init(expression: "sink(kind:\"footnote\",scope:\"page\")")))
        #expect(mirrored.pageCount == base.pageCount)
        #expect(Set(mirrored.lines.filter { $0.page == 1 }.map(\.column)) == [0, 1])
        func delta(_ page: Int) -> Double { page % 2 == 0 ? 0 : -40 }
        for (a,b) in zip(base.lines, mirrored.lines) {
            #expect(a.text == b.text && a.baseline == b.baseline && a.page == b.page)
            #expect(abs(b.x - a.x - delta(a.page)) < 0.00001)
            if let marker = a.marker { #expect(b.marker?.x == marker.x + delta(a.page)) }
        }
        for (a,b) in zip(base.images,mirrored.images) { #expect(b.x == a.x + delta(a.page)); #expect(b.regionX == a.regionX + delta(a.page)) }
        for (a,b) in zip(base.tableRows,mirrored.tableRows) {
            #expect(b.x == a.x + delta(a.page))
            for (c,d) in zip(a.cells,b.cells) { #expect(d.x == c.x + delta(a.page)) }
        }
        for (a,b) in zip(base.verbatimFragments,mirrored.verbatimFragments) { #expect(b.x == a.x + delta(a.page)) }
        for (a,b) in zip(base.links,mirrored.links) { #expect(b.x == a.x + delta(a.page)) }
        for (a,b) in zip(base.bookmarks,mirrored.bookmarks) { #expect(b.x == a.x + delta(a.page)) }
        for (a,b) in zip(base.destinations,mirrored.destinations) { #expect(b.x == a.x + delta(a.page)) }
        for (a,b) in zip(base.noteDestinations,mirrored.noteDestinations) { #expect(b.x == a.x + delta(a.page)) }
        for (a,b) in zip(base.registeredObjects,mirrored.registeredObjects) { #expect(b.x == a.x + delta(a.page)) }
        for (a,b) in zip(base.pageFootnoteAreas,mirrored.pageFootnoteAreas) { #expect(b.x == a.x + delta(a.page)) }
        #expect(!mirrored.images.isEmpty && !mirrored.tableRows.isEmpty && !mirrored.noteDestinations.isEmpty)
    }

    @Test
    func xadBindingMarginsAndSideDictionariesKeepAConstantBody() throws {
        let doc = AdocParser().parse(text: """
        = Duplex
        :page.masters: {default:{duplex:true,margins:{inner:"80pt",outer:"40pt",recto:{inner:"90pt",outer:"30pt"},verso:{inner:"70pt",outer:"50pt"}}}}

        Body.
        """, xadOptions: .init(enabled: true))
        let geometry = try NativePDFPageGeometry.resolve(doc)
        #expect(geometry.left == 90 && geometry.right == 30)
        #expect(geometry.margins(page: 1).left == 50 && geometry.margins(page: 1).right == 70)
        let inherited = AdocParser().parse(text: """
        = Inherited
        :page.masters: {default:{duplex:true,margins:{inner:"80pt",outer:"40pt",recto:{inner:"90pt",outer:"30pt"},verso:{}}}}

        Body.
        """, xadOptions: .init(enabled: true))
        let inheritedGeometry = try NativePDFPageGeometry.resolve(inherited)
        #expect(inheritedGeometry.margins(page: 1).left == 40 && inheritedGeometry.margins(page: 1).right == 80)
    }

    @Test
    func longTitlesAreEllipsizedAndNoteTextIsExcludedFromContext() throws {
        let heading = String(repeating: "Á section ", count: 25).trimmingCharacters(in: .whitespaces)
        let layout = try render("== \(heading) footnote:[Private note body]\n\nText.", options: .init(
            pageGeometry: .init(width: 350, height: 900, left: 30, right: 30),
            decoration: .init(running: .init(header: "{section}"))))
        let running = try #require(layout.runningText.first)
        #expect(running.truncated && running.text.hasSuffix("…"))
        #expect(!running.fullText.contains("Private") && !running.fullText.hasSuffix("1"))
        #expect(running.width <= layout.contentWidth)
    }

    @Test(arguments: [(1,"I"),(4,"IV"),(9,"IX"),(49,"XLIX"),(944,"CMXLIV"),(3999,"MMMCMXCIX")])
    func romanLabelsUseSubtractiveNotation(_ number: Int, _ expected: String) throws {
        #expect(try NativePDFPageNumbering(style: .upperRoman, start: number).label(page: 0) == expected)
    }

    @Test(arguments: [
        #"{default:{duplex:true,margins:{inner:"60pt",left:"20pt"}}}"#,
        #"{default:{duplex:true,margins:{recto:{inner:"60pt"},verso:{outer:"20pt"}}}}"#,
        #"{default:{duplex:true,margins:{verso:{top:"30pt"}}}}"#,
        #"{default:{margins:{inner:"60pt"}}}"#
    ])
    func incompatibleSideGeometryIsRejected(_ master: String) {
        #expect(throws: NativePDFError.self) { try render("= Invalid\n:page.masters: \(master)\n\nText.") }
    }

    @Test(arguments: [NativePDFNotePlacement.footnotes, .sectionEndnotes])
    func noteContinuationsAndSyntheticNotesHeadingsRetainSectionContext(_ placement: NativePDFNotePlacement) throws {
        let note = String(repeating: "A long note continues beyond the short body and retains its section context. ", count: 150)
        let source = "== Alongside the body\n\nShort body footnote:[\(note)]."
        let layout = try render(source, options: .init(
            pageGeometry: .init(width: 420, height: 595, left: 30, right: 30, top: 48, bottom: 42, columns: 2),
            decoration: .init(running: .init(header: "{section}")), notePlacement: placement))
        let last = try #require(layout.pageFrames.last)
        #expect(last.section == "Alongside the body" && last.chapter == "Alongside the body")
        let finalLines = layout.lines.filter { $0.page == last.page }
        #expect(finalLines.allSatisfy { $0.kind == .footnote || $0.kind == .endnote })
        #expect(layout.runningText.last?.text == "Alongside the body")
    }

    @Test
    func templatesEscapeBracesAndDoNotReinterpretInsertedValues() throws {
        #expect(try PageFurniture.expand("{{page}} {section}", values: ["section":"Literal {page}"]) == "{page} Literal {page}")
    }

    @Test(arguments: ["{unknown}", "{page", "page}", "Two\nlines", " trailing "])
    func badTemplatesFailEvenWhenSuppressed(_ template: String) {
        #expect(throws: NativePDFError.self) {
            try render("Text.", options: .init(decoration: .init(running: .init(header: template, suppressFirstPage: true))))
        }
    }

    @Test
    func impossibleFurnitureAndUnsupportedNumberingFailExplicitly() {
        for options in [
            NativePDFOptions(decoration: .init(header: "Static", running: .init(header: "Dynamic"))),
            .init(pageGeometry: .init(top: 10), decoration: .init(running: .init(header: "Header"))),
            .init(pageGeometry: .init(left: 80, right: 40, duplex: true, versoLeft: 20, versoRight: 20)),
            .init(pageNumbering: .init(start: 0)), .init(pageNumbering: .init(format: "literal")),
            .init(pageNumbering: .init(format: "{unknown}")), .init(pageNumbering: .init(style: .upperRoman, start: 4000)),
            .init(pageNumbering: .init(start: Int.max))
        ] {
            #expect(throws: NativePDFError.self) { try render("First.\n\npagebreak::[]\n\nSecond.", options: options) }
        }
        #expect(throws: NativePDFError.self) { try render("= Invalid\n:counters: {page:{within:\"section\"}}\n\nBody.") }
        #expect(throws: NativePDFError.self) { try render("= Invalid\n:counters: {page:{}}\n:counter-map: {figure:\"page\"}\n\nBody.") }
    }
}
