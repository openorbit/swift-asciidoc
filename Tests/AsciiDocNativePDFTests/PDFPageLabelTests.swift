import Foundation
import AsciiDocCore
import SwiftPDF
import Testing
@testable import AsciiDocNativePDF

@Suite("Native PDF viewer page labels")
struct PDFPageLabelTests {
    private func render(_ source: String = "First.\n\npagebreak::[]\n\nSecond.", options: NativePDFOptions = .init()) throws -> PageLayout {
        let result = try NativePDFRenderer(options: options).render(AdocParser().parse(text: source))
        return try JSONDecoder().decode(PageLayout.self, from: result.layoutJSON)
    }

    @Test(arguments: [NativePDFPageNumbering.Style.decimal, .lowerRoman, .upperRoman])
    func simpleFormatsUseOneRangeWithTheCorrectStyleAndStart(_ style: NativePDFPageNumbering.Style) throws {
        let layout = try render(options: .init(pageNumbering: .init(style: style, start: 5, format: "章 😀-{n}")))
        let expected: PDFPageLabel.Style = style == .decimal ? .decimal : style == .lowerRoman ? .lowerRoman : .upperRoman
        #expect(try PDFPageLabelBridge.ranges(for: layout) == [.init(pageIndex: 0, style: expected, prefix: "章 😀-", start: 5)])
    }

    @Test(arguments: ["({n})", "{n}/{n}", "§{n}😀", "{n} suffix", "{n}{n}"])
    func suffixesAndRepeatedTokensUseExactFixedLabels(_ format: String) throws {
        let layout = try render(options: .init(pageNumbering: .init(style: .upperRoman, start: 4, format: format)))
        #expect(try PDFPageLabelBridge.ranges(for: layout) == layout.pageLabels.enumerated().map {
            PDFPageLabel(pageIndex: $0.offset, style: nil, prefix: $0.element)
        })
    }

    @Test
    func bookRangesRestartAtTheFinalBodyPageAndIncludeUnprintedBlanks() throws {
        let layout = try render("""
        = A book

        Front matter.

        [[body]]
        == First

        Body text.

        == Second

        Final text.
        """, options: .init(pageNumbering: .init(start: 10, format: "Body {n}"),
            bookLayout: .init(bodyStartID: "body", chapterStarts: .recto)))
        #expect(layout.blankPages == [1, 3])
        #expect(layout.pageLabels == ["i", "ii", "Body 10", "Body 11", "Body 12"])
        #expect(try PDFPageLabelBridge.ranges(for: layout) == [
            .init(pageIndex: 0, style: .lowerRoman),
            .init(pageIndex: 2, prefix: "Body ", start: 10)
        ])
    }

    @Test
    func ordinaryDocumentsHaveAnExplicitDecimalRange() throws {
        let layout = try render()
        #expect(try PDFPageLabelBridge.ranges(for: layout) == [.init(pageIndex: 0)])
    }

    @Test
    func inconsistentFinalLabelsAreRejectedBeforeWritingMetadata() throws {
        var layout = try render()
        layout.pageLabels[1] = "wrong"
        #expect(throws: NativePDFError.self) { try PDFPageLabelBridge.ranges(for: layout) }
        layout.pageLabels = ["1", "2"]
        layout.pageSequences = []
        #expect(throws: NativePDFError.self) { try PDFPageLabelBridge.ranges(for: layout) }
    }
}
