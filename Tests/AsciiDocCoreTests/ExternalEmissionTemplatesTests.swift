import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender

@Suite("External emission templates")
struct ExternalEmissionTemplatesTests {
    @Test
    func latexDocumentIncludesTitleAndBody() throws {
        let templates = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Templates")
        let renderer = DocumentRenderer(engine: StencilTemplateEngine(templateRoot: templates.path),
            config: .init(backend: .latex))
        let document = AdocParser().parse(text: "= Title & Details\n\nA paragraph with *strong* text.\n\n|===\n|100% |a_b\n|===\n")
        let output = try renderer.render(document: document)
        #expect(output.contains("Title \\& Details"))
        #expect(output.contains("A paragraph with \\textbf{strong} text."))
        #expect(output.contains("100\\%"))
        #expect(output.contains("a\\_b"))
    }

    @Test
    func docbookURLsAndUnknownMacrosUseDocbookElements() {
        let renderer = DocBookInlineRenderer()
        let output = renderer.render([
            .inlineMacro(name: "https", target: "//example.com", body: "A link", span: nil),
            .inlineMacro(name: "custom", target: "identifier", body: "Preserved label", span: nil)
        ], context: .init())
        #expect(output.contains("xlink:href=\"https://example.com\""))
        #expect(output.contains("xmlns:xlink="))
        #expect(output.contains("<phrase role=\"inline-macro-custom\" remap=\"identifier\">Preserved label</phrase>"))
        #expect(!output.contains("<inlinemacro"))
    }

    @Test
    func latexRemoteInlineImagePreservesLinkWithoutAnotherImageTool() {
        let output = LatexInlineRenderer().render([
            .inlineMacro(name: "image", target: "https://example.com/logo.svg", body: "Logo, 100", span: nil)
        ], context: .init())
        #expect(output == "\\href{https://example.com/logo.svg}{Logo}")
    }

    @Test
    func latexScriptsUseTextCommandsOutsideMathMode() {
        let output = LatexInlineRenderer().render([
            .superscript([.text("2", span: nil)], span: nil),
            .subscript([.text("n", span: nil)], span: nil)
        ], context: .init())
        #expect(output == "\\textsuperscript{2}\\textsubscript{n}")
    }

    @Test
    func latexCustomReferenceLabelsLinkWithoutAddingCounterText() {
        let output = LatexInlineRenderer().render([
            .xref(target:.init(raw:"entry"),text:[.emphasis([.text("Edition & date",span:nil)],span:nil)],span:nil),
            .text(" / ",span:nil),
            .xref(target:.init(raw:"section"),text:[],span:nil)
        ],context:.init())
        #expect(output == #"\hyperref[entry]{\textit{Edition \& date}} / \ref{section}"#)
    }

    @Test
    func docbookDocumentEscapesTitleForXMLProcessors() throws {
        let templates = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Templates")
        let renderer = DocumentRenderer(engine: StencilTemplateEngine(templateRoot: templates.path),
            config: .init(backend: .docbook5))
        let output = try renderer.render(document: AdocParser().parse(text: "= Title & Details\n\nBody.\n"))
        #expect(output.contains("<title>Title &amp; Details</title>"))
    }
}
