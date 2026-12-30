import Testing
@testable import AsciiDocCore

@Suite("Bibliography lists")
struct BibliographyTests {

    @Test
    func bibliography_items_capture_ids_and_labels() {
        let src = """
        [bibliography]
        * [[[taoup]]]Eric S. Raymond. _The Art of Unix Programming_. 2004.
        * [[[walsh,Walsh & Muellner]]]Walsh & Muellner. DocBook 5.
        """

        let parser = AdocParser()
        let doc = parser.parse(text: src)

        guard case .list(let list) = doc.blocks.first else {
            Issue.record("Expected list block")
            return
        }
        #expect(list.meta.attributes["style"]?.lowercased() == "bibliography")
        #expect(list.items.count == 2)

        let first = list.items[0]
        #expect(first.id == "taoup")
        #expect(first.reftext == nil)
        #expect(first.principal.plain.hasPrefix("Eric S. Raymond"))

        let second = list.items[1]
        #expect(second.id == "walsh")
        #expect(second.reftext?.plain == "Walsh & Muellner")
        #expect(second.principal.plain.hasPrefix("Walsh & Muellner"))
    }

    @Test
    func regular_list_leaves_triple_brackets_literal() {
        let src = """
        * [[[keep]]] literal anchor
        """

        let parser = AdocParser()
        let doc = parser.parse(text: src)

        guard case .list(let list) = doc.blocks.first else {
            Issue.record("Expected list block")
            return
        }
        guard let item = list.items.first else {
            Issue.record("Missing list item")
            return
        }
        #expect(item.id == nil)
        #expect(item.principal.plain.contains("[[[keep]]]"))
    }
}

@Suite("Bibliography sections")
struct BibliographySectionTests {
    @Test
    func sectionStyleCapturesEntriesInItsSubtreeAndStopsAtTheNextSibling() throws {
        let source = """
        [bibliography]
        == References

        * [[[first]]] First work.

        === Papers

        * [[[second,2]]] Second work.

        == Ordinary

        * [[[literal]]] Ordinary text.
        """
        let document = AdocParser().parse(text:source)
        guard case .section(let refs) = try #require(document.blocks.first),
              case .list(let list) = try #require(refs.blocks.first),
              case .section(let papers) = refs.blocks[1],
              case .list(let nested) = try #require(papers.blocks.first),
              case .section(let ordinary) = document.blocks[1],
              case .list(let normal) = try #require(ordinary.blocks.first) else { Issue.record("Expected bibliography sections and lists"); return }
        #expect(list.meta.attributes["style"] == "bibliography")
        #expect(list.items.first?.id == "first")
        #expect(nested.items.first?.id == "second")
        #expect(nested.items.first?.reftext?.plain == "2")
        #expect(normal.meta.attributes["style"] == nil)
        #expect(normal.items.first?.id == nil)
        #expect(normal.items.first?.principal.plain.contains("[[[literal]]]") == true)
    }

    @Test(arguments:["bibliography", ".bibliography"])
    func listStyleAndRoleBothPreserveEntryMetadata(_ style: String) throws {
        let document = AdocParser().parse(text:"[\(style)]\n* [[[paper:2024,Smith]]] A work.")
        guard case .list(let list) = try #require(document.blocks.first) else { Issue.record("Expected list"); return }
        #expect(list.items.first?.id == "paper:2024")
        #expect(list.items.first?.reftext?.plain == "Smith")
        #expect(list.meta.attributes["style"] == "bibliography")
    }

    @Test
    func orderedListsWithinBibliographySectionsKeepTheirOrdinarySemantics() throws {
        let document = AdocParser().parse(text:"[bibliography]\n== References\n\n. [[[ordinary]]] An ordinary numbered list.")
        guard case .section(let section) = try #require(document.blocks.first),
              case .list(let list) = try #require(section.blocks.first) else { Issue.record("Expected list"); return }
        guard case .ordered = list.kind else { Issue.record("Expected ordered list"); return }
        #expect(list.items.first?.id == nil)
        #expect(list.meta.attributes["style"] == nil)
    }
}
