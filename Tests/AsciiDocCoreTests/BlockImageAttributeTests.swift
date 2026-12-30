import Testing
@testable import AsciiDocCore

@Suite("Block image attributes")
struct BlockImageAttributeTests {
    @Test
    func positionalImageAttributesRetainOrderAndQuotedCommas() throws {
        let document = AdocParser().parse(text: "image::figure.png[\"A = B, compared\",320,180]")
        guard case .blockMacro(let image) = try #require(document.blocks.first) else {
            Issue.record("Expected block image"); return
        }
        #expect(image.attributes["alt"] == "A = B, compared")
        #expect(image.attributes["width"] == "320")
        #expect(image.attributes["height"] == "180")
    }

    @Test
    func emptyAltKeepsWidthAndHeightInTheirSlots() {
        #expect(parseMacroAttributeList(",320,180", positionalNames: ["alt", "width", "height"]) == ["width": "320", "height": "180"])
    }

    @Test
    func namedImageAttributesOverridePositionalDimensions() {
        let attributes = parseMacroAttributeList("alt=Named, Positional, 100, width=50%", positionalNames: ["alt", "width", "height"])
        #expect(attributes["alt"] == "Named")
        #expect(attributes["width"] == "50%")
    }

    @Test
    func otherMacrosRetainBareFlagSemantics() {
        #expect(parseMacroAttributeList("flag, mode=fast") == ["flag": "", "mode": "fast"])
        #expect(parseMacroAttributeList("value=\"a\\\",b\", mode=fast")["mode"] == "fast")
    }
}
