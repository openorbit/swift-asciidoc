import Foundation
import AsciiDocCore
import Testing
@testable import AsciiDocNativePDF
@testable import NativePDFSpecimens

@Suite("Native object captions")
struct CaptionPolicyTests {
    private func render(_ source: String, geometry: NativePDFPageGeometry = .init(), style: NativePDFStyle = .init(), notes: NativePDFNotePlacement = .footnotes, pageNotes: Bool = false) throws -> PageLayout {
        let document = AdocParser().parse(text: "= Captions\n:imagesdir: Images\n" + source, xadOptions: .init(enabled: true))
        let result = try NativePDFRenderer(options: .init(style: style, pageGeometry: geometry, notePlacement: notes,
            noteSink: pageNotes ? NativePDFNoteSink(expression: "sink(kind:\"footnote\",scope:\"page\")") : nil))
            .render(document, sourceURL: NativePDFSpike.resource("image-specimen", extension: "adoc"))
        return try JSONDecoder().decode(PageLayout.self, from: result.layoutJSON)
    }
    private func check(_ layout: PageLayout) throws {
        for caption in layout.captions {
            let lines = caption.lineIndices.map { layout.lines[$0] }
            if caption.position == .none { #expect(lines.isEmpty); continue }
            guard let first = lines.first, let last = lines.last else { continue }
            #expect(lines.allSatisfy { $0.page == first.page && $0.column == first.column })
            let origin = layout.columnX(first.column, page: first.page)
            let body = layout.lines.filter { $0.blockID == caption.bodyBlockID && $0.kind != .caption && $0.kind != .image }
            let boxes = layout.tableRows.filter { $0.blockID == caption.bodyBlockID }.map { ($0.page, $0.column, $0.top, $0.top + $0.height) }
                + layout.verbatimFragments.filter { $0.blockID == caption.bodyBlockID }.map { ($0.page, $0.column, $0.top, $0.top + $0.height) }
                + layout.images.filter { $0.blockID == caption.bodyBlockID }.map { ($0.page, $0.column, $0.top, $0.top + $0.height) }
            #expect(!body.isEmpty || !boxes.isEmpty)
            let terminal = try #require(caption.position == .top ? boxes.first : boxes.last)
            #expect(first.page == terminal.0 && first.column == terminal.1)
            if caption.position == .top { #expect(last.baseline < terminal.2 + 0.00001) }
            else { #expect(first.baseline > terminal.3) }
            for line in lines {
                // Captions inside lists align within the object's indented body frame.
                let left = boxes.first { $0.0 == line.page && $0.1 == line.column }.map { _ in
                    layout.verbatimFragments.first { $0.blockID == caption.bodyBlockID && $0.page == line.page && $0.column == line.column }?.x
                        ?? layout.tableRows.first { $0.blockID == caption.bodyBlockID && $0.page == line.page && $0.column == line.column }?.x
                        ?? layout.images.first { $0.blockID == caption.bodyBlockID }?.regionX ?? origin
                } ?? origin
                let measure = layout.columnWidth - (left - origin)
                let shift = caption.alignment == .center ? (measure - line.width) / 2 : caption.alignment == .right ? measure - line.width : 0
                #expect(abs(line.x - left - shift) < 0.00001)
            }
        }
        for entry in layout.generatedEntries {
            let object = try #require(layout.registeredObjects.first { $0.object.id == entry.objectID })
            #expect(entry.displayedPage == object.page + 1)
        }
    }

    @Test(arguments: ["left", "center", "right"])
    func figureTopCaptionsAlignIndependentlyOfTheirImage(_ alignment: String) throws {
        let layout = try render("""
        :objects: {figure:{caption:{position:"top",align:"\(alignment)"}}}

        .A caption with https://example.com[linked text]
        image::badge.png[Badge,width=60,align=left]
        """)
        let image = try #require(layout.images.first)
        #expect(image.captionPosition == .top && image.alignment == .left)
        try check(layout)
    }

    @Test(arguments: ["table", "listing", "literal"])
    func bottomCaptionsFollowTheFinalObjectFragment(_ kind: String) throws {
        let block = kind == "table" ? "[options=header]\n|===\n| H1 | H2\n" + (1...20).map { "| Row \($0) | Value\n" }.joined() + "|===" :
            (kind == "literal" ? "....\n" : "----\n") + (1...45).map { "source \($0)" }.joined(separator: "\n") + (kind == "literal" ? "\n...." : "\n----")
        let layout = try render(":objects: {\(kind):{caption:{position:\"bottom\",align:\"right\"}}}\n\n.Caption after the body\n\(block)",
            geometry: .init(width: 420, height: 330, left: 30, right: 30, top: 40, bottom: 40, columns: 2, columnGap: 18))
        #expect(layout.pageCount > 1 || Set(layout.lines.map(\.column)).count == 2)
        try check(layout)
        let caption = try #require(layout.captions.first { $0.kind == kind })
        let object = try #require(layout.registeredObjects.first { $0.object.kind == kind })
        #expect(object.object.blockID == caption.bodyBlockID)
        #expect(object.page < layout.lines[caption.lineIndices[0]].page || object.column <= layout.lines[caption.lineIndices[0]].column)
    }

    @Test(arguments: ["table", "listing", "literal"])
    func topCaptionsCenterWithinTheObjectFrame(_ kind: String) throws {
        let block = kind == "table" ? "|===\n| One | Two\n|===" : kind == "literal" ? "....\nliteral\n...." : "----\ncode\n----"
        var style = NativePDFStyle(); style.paragraphAlignment = .justified
        let layout = try render(":objects: {\(kind):{caption:{position:\"top\",align:\"center\"}}}\n\n.A centered title\n\(block)", style: style)
        try check(layout)
        #expect(layout.lines.filter { $0.kind == .caption }.allSatisfy { $0.wordSpacing == 0 })
    }

    @Test
    func perBlockOverridesAndAPIStylesHaveTheExpectedPrecedence() throws {
        var style = NativePDFStyle(); style.captions["figure"] = .init(position: .top, alignment: .right)
        let layout = try render("""
        :objects: {figure:{caption:{position:"bottom",align:"center"}}}

        .One
        image::badge.png[Badge,width=40]

        .Two
        [captionpos=top,captionalign=left]
        image::badge.png[Badge,width=40]
        """, style: style)
        #expect(layout.captions.map(\.position) == [.bottom, .top])
        #expect(layout.captions.map(\.alignment) == [.center, .left])
        try check(layout)
    }

    @Test
    func suppressedCaptionsRetainCountersReferencesAndObjectListsWithoutPaintingLabels() throws {
        let layout = try render("""
        :counters: {items:{format:"Object {n}"}}
        :counter-map: {figure:"items",listing:"items",table:"items"}
        :objects: {figure:{caption:{position:"none"}},listing:{caption:{position:"none"}},table:{caption:{position:"none"}}}

        listof::items[]

        [[f]]
        .Hidden figure
        image::badge.png[Badge,width=30]

        [[l]]
        .Hidden listing
        ----
        unchanged code
        ----

        [[t]]
        .Hidden table
        |===
        | One | Two
        |===

        <<f>> and <<l>> and <<t>>.
        """)
        #expect(layout.captions.count == 3 && layout.captions.allSatisfy { $0.lineIndices.isEmpty })
        #expect(layout.registeredObjects.map { $0.object.number } == [1, 2, 3])
        #expect(layout.generatedEntries.count == 3)
        #expect(layout.lines.contains { $0.kind == .listing && $0.text == "unchanged code" })
        #expect(layout.lines.filter { $0.kind == .image || $0.kind == .caption }.isEmpty)
        #expect(layout.lines.last?.text == "Object 1: Hidden figure and Object 2: Hidden listing and Object 3: Hidden table.")
        try check(layout)
    }

    @Test
    func hidingCaptionsDoesNotLeavePhantomFootnotesOrInventTitles() throws {
        let layout = try render("""
        :objects: {figure:{caption:{position:"none"}},listing:{caption:{position:"none"}}}

        .Suppressed footnote:[Invisible note]
        image::badge.png[Badge,width=30]

        .Also hidden footnote:[Another invisible note]
        ----
        code
        ----

        image::badge.png[Badge,width=30,captionpos=top]
        """)
        #expect(layout.footnotes.isEmpty && layout.footnoteSources.isEmpty)
        #expect(layout.captions.allSatisfy { $0.lineIndices.isEmpty })
    }

    @Test(arguments: [false, true])
    func bottomCaptionNotesStayWithTheLastRowAndListingFragment(_ pageNotes: Bool) throws {
        let layout = try render("""
        :objects: {table:{caption:{position:"bottom",align:"center"}},listing:{caption:{position:"bottom"}}}

        .Last row caption footnote:[Table caption note]
        [options=header]
        |===
        | H1 | H2
        \((1...14).map { "| Row \($0) | Value" }.joined(separator: "\n"))
        |===

        .Listing caption footnote:[Listing caption note]
        ----
        \((1...25).map { "line \($0)" }.joined(separator: "\n"))
        ----
        """, geometry: .init(width: 440, height: 350, left: 30, right: 30, top: 40, bottom: 40, columns: 2), pageNotes: pageNotes)
        try check(layout)
        #expect(layout.footnotes.count == 2)
        for note in layout.footnotes {
            let captionLine = try #require(layout.lines.first { $0.runs.contains { $0.footnote?.occurrenceID == note.referenceIDs.first } })
            #expect(captionLine.page == note.page)
            #expect(pageNotes || captionLine.column == note.column)
        }
    }

    @Test
    func captionPlacementWorksInsideListsWithMirroredFramesAndEndnotes() throws {
        let layout = try render("""
        :objects: {listing:{caption:{position:"bottom",align:"center"}},table:{caption:{position:"bottom",align:"right"}}}

        pagebreak::[]

        * An item
        +
        .A listing footnote:[An endnote]
        ----
        code
        ----
        +
        .A table
        |===
        | One | Two
        |===
        """, geometry: .init(left: 70, right: 40, columns: 2, duplex: true), notes: .documentEndnotes)
        try check(layout)
        #expect(layout.endnotes.count == 1)
        #expect(layout.captions.allSatisfy { !$0.lineIndices.isEmpty })
    }

    @Test(arguments: [
        "{figure:{caption:{position:\"side\"}}}", "{table:{caption:{align:\"justify\"}}}",
        "{listing:{caption:{align:true}}}", "{equation:{caption:{position:\"top\"}}}",
        "{figure:{caption:{unknown:1}}}", "{figure:{caption:3}}", "{figure:{label:{position:\"left\"}}}"
    ])
    func unsupportedPresentationFailsExplicitly(_ value: String) {
        #expect(throws: NativePDFError.self) { try render(":objects: \(value)\n\nText.") }
    }

    @Test
    func impossibleCaptionKeepsFailInsteadOfOrphaningTheCaption() {
        #expect(throws: NativePDFError.self) {
            try render(":objects: {listing:{caption:{position:\"bottom\"}}}\n\n." + String(repeating: "A long caption ", count: 40) + "\n----\ncode\n----",
                geometry: .init(width: 250, height: 220, left: 30, right: 30, top: 40, bottom: 40))
        }
    }
}
