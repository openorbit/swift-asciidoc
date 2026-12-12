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
}
