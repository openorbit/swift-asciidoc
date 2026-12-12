import Foundation
import AsciiDocCore
import Testing
@testable import AsciiDocNativePDF
@testable import NativePDFSpecimens

@Suite("Native PDF navigation")
struct NavigationTests {
    private func layout(_ source: String, geometry: NativePDFPageGeometry = .init()) throws -> PageLayout {
        try Paginator(fonts: FontCatalog()).layout(makeBlocks(source), geometry: geometry)
    }

    @Test
    func forwardReferencesUseReftextThenTitleThenID() throws {
        let result = try layout("""
        xref:next[] and <<titled>> and xref:plain[] and link:#plain[Explicit label].

        [[next,The next part]]
        == Title

        [[titled]]
        .A caption
        ----
        code
        ----

        [[plain]]
        Body.
        """)
        #expect(result.lines.first!.text == "The next part and A caption and plain and Explicit label.")
        #expect(Set(result.destinations.map(\.id)) == ["next", "titled", "plain"])
        #expect(result.links.map(\.target.value) == ["next", "titled", "plain", "plain"])
    }

    @Test
    func targetsSurviveStylesAndGraphemeSplits() throws {
        let source = "https://example.com/a%20b[*office affinity* and _a quieter phrase_ with a deliberately long label wrapping through the text region]"
        let result = try layout(source,
            geometry: .init(width: 350, height: 300, left: 20, right: 20, top: 30, bottom: 30, columns: 2))
        #expect(result.links.count > 3)
        #expect(result.links.allSatisfy { $0.target.value == "https://example.com/a%20b" })
        #expect(Set(result.lines.flatMap(\.runs).map(\.style)) == [.regular, .bold, .italic])
        #expect(result.lines.flatMap(\.runs).allSatisfy { $0.link != nil })
        let runs = [StyledRun(text: String(repeating: "a\u{0301}", count: 40), style: .regular,
            link: .init(kind: .uri, value: "https://example.com"))]
        let lines = try LineBreaker(fonts: FontCatalog()).wrap(runs, size: 12, width: 35)
        #expect(lines.count > 1 && lines.flatMap { $0 }.allSatisfy { $0.link == runs[0].link })
        #expect(lines.flatMap { $0 }.map(\.text).joined() == runs[0].text)
    }

    @Test
    func adjacentTextDoesNotAcquireAnotherRunsTarget() throws {
        let runs: [StyledRun] = [.init(text: "one", style: .regular),
            .init(text: "two", style: .regular, link: .init(kind: .uri, value: "https://example.com/two")),
            .init(text: "three", style: .regular, link: .init(kind: .uri, value: "https://example.com/three")),
            .init(text: "four", style: .regular)]
        let lines = try LineBreaker(fonts: FontCatalog()).wrap(runs, size: 12, width: 400)
        #expect(lines[0] == runs)
    }

    @Test
    func bookmarkHierarchyUsesLevelsAndFinalPagePositions() throws {
        let result = try layout("== Parent\n\nText.\n\n=== Child\n\nText.\n\npagebreak::[]\n\n==== Grandchild\n\nText.\n\n== Sibling\n\nText.")
        #expect(result.bookmarks.map(\.title) == ["Parent", "Child", "Grandchild", "Sibling"])
        #expect(result.bookmarks.map(\.parent) == [nil, 0, 1, nil])
        #expect(result.bookmarks.map(\.page) == [0, 0, 1, 1])
    }

    @Test
    func anchorsTargetCaptionsAndVerbatimDoesNotBecomeLinks() throws {
        let result = try layout("""
        [[table]]
        .Caption
        [cols="1,1"]
        |===
        | One | xref:table[Back]
        |===

        [[code]]
        .Source
        ----
        xref:missing[Literal]
        ----
        """)
        #expect(result.links.count == 1 && result.links[0].target.value == "table")
        let caption = result.lines.first { $0.kind == .caption }!
        #expect(result.destinations.first!.blockID == caption.blockID)
        #expect(result.destinations.first!.top < result.tableRows.first!.top)
    }

    @Test
    func duplicateMissingAndCrossDocumentReferencesFail() {
        for source in ["xref:missing[]", "xref:other.adoc#part[Other]", "[[same]]\nFirst.\n\n[[same]]\nSecond."] {
            #expect(throws: NativePDFError.self) { try makeBlocks(source) }
        }
        #expect(throws: NativePDFError.self) { try layout("[cols=\"1,1\"]\n|===\n| One | xref:missing[Missing]\n|===") }
    }

    @Test(arguments: ["relative.html", "javascript:alert(1)", "file:///tmp/file", "https:missing-host", "mailto:"])
    func unsupportedTargetsFail(_ value: String) {
        #expect(throws: NativePDFError.self) { try LinkTarget.link(value) }
    }

    @Test
    func urlsAreEncodedAndMailLinksRemainMailLinks() throws {
        #expect(try LinkTarget.link("https://example.com/café").value == "https://example.com/caf%C3%A9")
        #expect(try LinkTarget.link("mailto:reader@example.com").value == "mailto:reader@example.com")
    }

    @Test
    func bookmarksCanBeDisabledWhileInternalLinksRemain() throws {
        let document = AdocParser().parse(text: "xref:part[Jump]\n\n[[part]]\n== Part\n\nBody.")
        let result = try NativePDFRenderer(options: .init(sectionBookmarks: false)).render(document)
        let positioned = try JSONDecoder().decode(PageLayout.self, from: result.layoutJSON)
        #expect(positioned.bookmarks.isEmpty && positioned.destinations.count == 1 && positioned.links.count == 1)
    }

    @Test
    func imageDestinationsLandAboveTheirCaptions() throws {
        let source = "= Figure\n:imagesdir: Images\n\nxref:figure[]\n\n[[figure,The badge]]\n.Caption\nimage::badge.png[Badge,64pt]"
        let document = AdocParser().parse(text: source)
        let result = try NativePDFRenderer().render(document,
            sourceURL: NativePDFSpike.resource("image-specimen", extension: "adoc"))
        let positioned = try JSONDecoder().decode(PageLayout.self, from: result.layoutJSON)
        let image = try #require(positioned.images.first)
        let destination = try #require(positioned.destinations.first)
        #expect(destination.top == image.top && destination.page == image.page)
        #expect(destination.label == "The badge" && destination.top < (image.captionTop ?? 0))
    }

    @Test
    func aLinkedParagraphKeepsItsTargetAcrossColumnsAndPages() throws {
        let text = String(repeating: "A linked paragraph can continue through the next region. ", count: 40)
        let document = AdocDocument(blocks: [.paragraph(.init(text: .init(inlines: [
            .link(target: "https://example.com/continued", text: [.text(text, span: nil)], span: nil)
        ])))])
        let result = try NativePDFRenderer(options: .init(pageGeometry: .init(width: 350, height: 300,
            left: 20, right: 20, top: 30, bottom: 30, columns: 2))).render(document)
        let positioned = try JSONDecoder().decode(PageLayout.self, from: result.layoutJSON)
        #expect(positioned.pageCount > 1)
        #expect(Set(positioned.links.map { $0.page * 2 + $0.column }).count > 2)
        #expect(positioned.links.allSatisfy { $0.target.value == "https://example.com/continued" })
        #expect(positioned.lines.allSatisfy { $0.runs.allSatisfy { $0.link != nil } })
    }

    @Test
    func bundledNavigationHasForwardLinksAndAllFontStyles() throws {
        let url = try NativePDFSpike.resource("navigation-specimen", extension: "adoc")
        let document = AdocParser().parse(text: try String(contentsOf: url, encoding: .utf8), xadOptions: .init(enabled: true))
        let result = try NativePDFRenderer(options: .init(columns: 2, columnGap: 24)).render(document, sourceURL: url)
        let positioned = try JSONDecoder().decode(PageLayout.self, from: result.layoutJSON)
        #expect(positioned.destinations.count == 5 && positioned.bookmarks.count == 5)
        #expect(positioned.links.count > 10)
        #expect(Set(positioned.lines.flatMap(\.runs).map(\.style)) == [.regular, .bold, .italic, .code])
        #expect(positioned.links.contains { $0.target.value == "details" && $0.page == 0 })
        #expect(positioned.destinations.contains { $0.id == "details" && $0.page > 0 })
        #expect(!positioned.links.contains { $0.target.value.contains("not-an-annotation") })
    }
}
