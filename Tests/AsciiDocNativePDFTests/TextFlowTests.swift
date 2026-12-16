import Foundation
import Testing
import AsciiDocCore
@testable import AsciiDocNativePDF

@Suite("Native PDF text flow and shaping")
struct TextFlowTests {
    @Test func smallCapsMeasurePaintAndExtractTheSameLogicalText() throws {
        let fonts = try FontCatalog()
        let source: [AdocInline] = [.styled([.text("MiXeD ßeta",span:nil)],style:.init(smallCaps:.on),span:nil)]
        let runs = try SemanticFlow.runs(source,style:.regular)
        let lines = try LineBreaker(fonts:fonts).wrap(runs,size:12,width:45)
        let wrapped = lines.flatMap { $0 }
        #expect(lines.map { $0.map(\.logicalText).joined() }.joined(separator:" ") == "MiXeD ßeta")
        #expect(wrapped.allSatisfy { $0.smallCaps == true })
        let segments = runs[0].textSegments(12)
        #expect(segments.map(\.text).joined() == "MIXED SSETA")
        #expect(segments.contains { abs($0.size-9.6) < 0.00001 })
        #expect(segments.contains { $0.size == 12 })
        let measured = segments.reduce(0) { $0 + fonts[.regular].pdf.width(of:$1.text,size:$1.size) }
        #expect(abs(measured-fonts.width(runs[0],size:12)) < 0.00001)
    }
    @Test func combinedEmphasisAndIndividualResetsChooseTheCorrectFace() throws {
        let nodes: [AdocInline] = [.strong([.emphasis([.text("both",span:nil),.styled([.text("bold",span:nil)],style:.init(italic:.off),span:nil),.styled([.text("italic",span:nil)],style:.init(bold:.off),span:nil)],span:nil)],span:nil)]
        let runs = try SemanticFlow.runs(nodes,style:.regular)
        #expect(runs.map(\.style) == [.boldItalic,.bold,.italic])
        var fonts = try NativePDFFontSet.bundled()
        fonts.boldItalic = nil
        let catalog = try FontCatalog(fonts:fonts)
        #expect(throws:NativePDFError.self) { try catalog.validateEquations([.init(id:0,kind:.paragraph,runs:runs)],style:.init()) }
    }
    @Test func semanticScriptsKeepSizePositionAndLinksThroughLineBreaking() throws {
        let fonts = try FontCatalog()
        let input: [AdocInline] = [.text("H",span:nil),.subscript([.text("2",span:nil)],span:nil),.text("O and x",span:nil),.superscript([.link(target:"https://example.com",text:[.text("23",span:nil)],span:nil)],span:nil)]
        let runs = try SemanticFlow.runs(input,style:.regular)
        let lines = try LineBreaker(fonts:fonts).wrap(runs,size:12,width:100)
        let wrapped = lines.flatMap { $0 }
        let high = try #require(wrapped.first { $0.script == .superscript })
        let low = try #require(wrapped.first { $0.script == .subscript })
        #expect(abs(high.fontSize(12)-8.4) < 0.00001)
        #expect(high.baseline(100,size:12) < 100)
        #expect(low.baseline(100,size:12) > 100)
        #expect(high.link != nil)
        #expect(wrapped.map(\.text).joined() == "H2O and x23")
        #expect(fonts.width(high,size:12) < fonts[.regular].pdf.width(of:high.text,size:12))
        let metrics = TextRowMetrics(runs,size:12,leading:12,fonts:fonts)
        #expect(metrics.height > 12)
        var coalesced: [StyledRun] = []
        for run in runs { LineBreaker.append(run,to:&coalesced) }
        #expect(coalesced.contains { $0.script == .subscript && $0.text == "2" })
    }
    @Test
    func mixedStyleWordsRemainTogether() throws {
        let fonts = try FontCatalog()
        let runs: [StyledRun] = [.init(text: "first half", style: .regular),
            .init(text: "word", style: .bold), .init(text: " last", style: .regular)]
        let breaker = LineBreaker(fonts: fonts)
        let width = fonts.width([.init(text: "half", style: .regular), .init(text: "word", style: .bold)], size: 12) + 0.01
        let lines = try breaker.wrap(runs, size: 12, width: width)
        #expect(lines.contains { $0.map(\.text).joined() == "halfword" })
        #expect(lines.flatMap { $0 }.contains { $0.style == .bold && $0.text == "word" })
        #expect(lines.allSatisfy { fonts.width($0, size: 12) <= width })
    }

    @Test
    func oversizedWordsBreakAtGraphemeBoundaries() throws {
        let fonts = try FontCatalog()
        let text = String(repeating: "a\u{0301}", count: 40)
        let lines = try LineBreaker(fonts: fonts).wrap([.init(text: text, style: .regular)], size: 12, width: 35)
        #expect(lines.count > 1)
        #expect(lines.flatMap { $0 }.map(\.text).joined() == text)
        #expect(lines.allSatisfy { fonts.width($0, size: 12) <= 35 })
        #expect(lines.allSatisfy { $0.first?.text.unicodeScalars.first?.value == 0x61 })
    }

    @Test
    func specimenFlowsAcrossTwoPagesWithoutLosingContent() throws {
        let fonts = try FontCatalog()
        let source = try String(contentsOf: NativePDFTestFixtures.resource("specimen", extension: "adoc"), encoding: .utf8)
        let blocks = try makeBlocks(source)
        let layout = try Paginator(fonts: fonts).layout(blocks)
        #expect(layout.pageCount == 2)
        #expect(layout.lines.allSatisfy { $0.width <= layout.contentWidth + 0.001 })
        #expect(layout.lines.allSatisfy { $0.baseline >= layout.top && $0.baseline < layout.height - layout.bottom })
        func normalized(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        for block in blocks {
            let actual = layout.lines.filter { $0.blockID == block.id }.map(\.text).joined(separator: " ")
            #expect(normalized(actual) == normalized(block.runs.map(\.text).joined()))
        }
        for index in blocks.indices.dropLast() where blocks[index].kind == .heading {
            let heading = try #require(layout.lines.last { $0.blockID == blocks[index].id })
            let following = try #require(layout.lines.first { $0.blockID == blocks[index + 1].id })
            #expect(heading.page == following.page)
        }
    }

    @Test(arguments: ["AVATAR To WA", "office affinity efficient", "a\u{0301} a\u{0323}\u{0301}"])
    func independentShapingMatchesReportedMeasurement(_ text: String) throws {
        let evidence = try ProbeFontCatalog()[.regular].evidence(text, size: 25, style: .regular)
        #expect(abs(evidence.upstreamMeasuredWidth - evidence.referenceShapedWidth) < 0.00001)
        #expect(!evidence.glyphs.isEmpty)
    }

    @Test
    func specimenFontsExerciseKerningLigaturesAndMarkOffsets() throws {
        let fonts = try ProbeFontCatalog()
        let kerning = fonts[.regular].evidence("AVATAR To WA", size: 25, style: .regular)
        let ligatures = fonts[.regular].evidence("office affinity efficient", size: 25, style: .regular)
        let marks = fonts[.regular].evidence("a\u{0323}\u{0301}", size: 25, style: .regular)
        #expect(abs(kerning.nominalAdvance - kerning.referenceShapedWidth) > 0.5)
        #expect(abs(kerning.widthDiscrepancy) < 0.000001)
        #expect(ligatures.glyphs.contains { $0.clusterText == "ffi" })
        #expect(marks.glyphs.contains { $0.offsetX != 0 || $0.offsetY != 0 })
    }

    @Test
    func unsupportedBlocksFailInsteadOfDisappearing() throws {
        #expect(throws: NativePDFError.self) { try makeBlocks("term:: Unsupported description list.") }
    }

    @Test
    func combinedStylesUseTheMatchingFace() throws {
        let runs = try makeBlocks("*bold _and italic_*").flatMap(\.runs)
        #expect(runs.contains { $0.style == .boldItalic && $0.text == "and italic" })
        #expect(runs.contains { $0.style == .bold && $0.text == "bold " })
    }
}
