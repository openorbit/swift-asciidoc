import Testing
@testable import AsciiDocCore

@Suite("Nested section dispatch")
struct SectionDepthTests {
    @Test
    func fiveLevelsRetainMetadataAndReturnToSibling() throws {
        let source = """
        = Document

        [[first,First reference]]
        == First

        === Second

        ==== Third

        ===== Fourth

        ====== Fifth

        Deep text.

        == Sibling

        Sibling text.
        """
        let document = AdocParser().parse(text: source)
        #expect(document.blocks.count == 2)
        guard case .section(let first) = document.blocks[0], case .section(let sibling) = document.blocks[1] else {
            Issue.record("Expected sibling sections"); return
        }
        #expect(first.id == "first" && first.reftext?.plain == "First reference")
        #expect(sibling.title.plain == "Sibling")
        var section = first
        for (index, title) in ["First", "Second", "Third", "Fourth", "Fifth"].enumerated() {
            #expect(section.title.plain == title)
            if index < 4 {
                guard case .section(let child) = try #require(section.blocks.first) else {
                    Issue.record("Expected nested section"); return
                }
                section = child
            }
        }
        guard case .paragraph(let paragraph) = try #require(section.blocks.first) else {
            Issue.record("Expected deepest paragraph"); return
        }
        #expect(paragraph.text.plain == "Deep text.")
    }

    @Test(arguments: ["[[sibling,Sibling reference]]", "[#sibling]", "[[sibling,Sibling reference]]\n[.important]\n.Caption"])
    func siblingMetadataDoesNotTurnItIntoAChild(_ metadata: String) throws {
        let source = "= Document\n\n== First\n\n=== Nested\n\nNested text.\n\n" + metadata + "\n== Sibling\n\nSibling text."
        let document = AdocParser().parse(text: source)
        #expect(document.blocks.count == 2)
        guard case .section(let first) = document.blocks.first,
              case .section(let sibling) = document.blocks.last else {
            Issue.record("Expected sibling sections"); return
        }
        #expect(first.title.plain == "First" && first.blocks.count == 1)
        #expect(sibling.title.plain == "Sibling" && sibling.id == "sibling")
        if metadata.contains("important") { #expect(sibling.meta.roles.contains("important")) }
        if metadata.contains("Sibling reference") {
            #expect(sibling.reftext?.plain == (metadata.contains("Caption") ? "Caption" : "Sibling reference"))
            #expect(sibling.meta.reftext?.plain == "Sibling reference")
        }
    }

    @Test
    func anchoredSiblingStartsAfterThePreviousAttributeScopeCloses() throws {
        let source = """
        = Document
        :flag: global

        == First
        [attrs]
        ----
        :flag: scoped
        ----

        === Nested

        {flag}

        [[sibling]]
        == Sibling

        {flag}
        """
        let document = AdocParser().parse(text: source, xadOptions: .init(enabled: true))
        #expect(document.blocks.count == 2)
        guard case .section(let first) = document.blocks.first,
              case .section(let nested) = first.blocks.first,
              case .paragraph(let scoped) = nested.blocks.first,
              case .section(let sibling) = document.blocks.last,
              case .paragraph(let restored) = sibling.blocks.first else {
            Issue.record("Expected nested and sibling paragraphs"); return
        }
        #expect(scoped.text.plain == "scoped")
        #expect(restored.text.plain == "global")
    }

}
