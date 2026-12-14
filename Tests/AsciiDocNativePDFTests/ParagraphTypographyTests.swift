import Foundation
import AsciiDocCore
import Testing
@testable import AsciiDocNativePDF

@Suite("Native paragraph typography")
struct ParagraphTypographyTests {
    private func render(_ source: String, style: NativePDFStyle = .init(), geometry: NativePDFPageGeometry = .init(), hyphenator: NativePDFHyphenator? = nil) throws -> PageLayout {
        let document = AdocParser().parse(text: source, xadOptions: .init(enabled: true))
        let result = try NativePDFRenderer(options: .init(style: style, pageGeometry: geometry, hyphenator: hyphenator)).render(document)
        return try JSONDecoder().decode(PageLayout.self, from: result.layoutJSON)
    }
    private func normalized(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    @Test
    func liangWeightsBoundariesAndExceptionsAreApplied() throws {
        let engine = try NativePDFHyphenator(language: "test", patterns: "ab1c bc2d c1de", leftMinimum: 2, rightMinimum: 2)
        #expect(engine.breakPositions(in: "abcde") == [2])
        let forbid = try NativePDFHyphenator(language: "test", patterns: "ab1c", exceptions: ["abcde"], rightMinimum: 2)
        #expect(forbid.breakPositions(in: "abcde").isEmpty)
        let exception = try NativePDFHyphenator(language: "test", patterns: "", exceptions: ["ab-cde"], rightMinimum: 2)
        #expect(exception.breakPositions(in: "abcde") == [2])
        #expect(engine.breakPositions(in: "abc").isEmpty)
    }

    @Test
    func bundledEnglishPatternsAndOriginalExceptionsAreAvailable() throws {
        let engine = try NativePDFHyphenator.bundled(language: "en_US")
        #expect(engine.language == "en-us")
        #expect(engine.breakPositions(in: "hyphenation") == [2, 6])
        #expect(engine.breakPositions(in: "table") == [2])
        #expect(engine.breakPositions(in: "project").isEmpty)
        #expect(engine.breakPositions(in: "projects").isEmpty)
    }

    @Test
    func customUnicodePatternsUseGraphemeIndicesAndCanonicalEquivalence() throws {
        let engine = try NativePDFHyphenator(language: "test", patterns: "é1lé", leftMinimum: 1, rightMinimum: 1)
        #expect(engine.breakPositions(in: "éléphant") == [1])
        #expect(engine.breakPositions(in: "e\u{301}léphant") == [1])
    }

    @Test(arguments: ["ab\\cd", "123", "ab-cd", "<tag>"])
    func malformedPatternDataIsRejected(_ pattern: String) {
        #expect(throws: NativePDFError.self) { try NativePDFHyphenator(language: "en", patterns: pattern) }
    }

    @Test
    func hyphenatedStyledWordsRetainTheirCompleteLogicalSourceExactlyOnce() throws {
        let fonts = try FontCatalog()
        let provider = try NativePDFHyphenator(language: "test", patterns: "", exceptions: ["re-pre-sen-ta-tion"], leftMinimum: 1, rightMinimum: 1)
        let target = try LinkTarget.link("https://example.com")
        let runs: [StyledRun] = [.init(text: "a repre", style: .regular, link: target), .init(text: "sentation end", style: .bold, link: target)]
        let width = fonts[.regular].pdf.width(of: "a re-", size: 12) + 0.01
        let lines = try LineBreaker(fonts: fonts).detailed(runs, size: 12, width: width, hyphenator: provider)
        #expect(lines.filter(\.hyphenated).count >= 2)
        #expect(normalized(lines.map { $0.runs.map(\.logicalText).joined() }.joined(separator: " ")) == "a representation end")
        #expect(lines.flatMap(\.runs).allSatisfy { $0.link == target })
        #expect(lines.flatMap(\.runs).contains { $0.style == .bold })
        #expect(lines.allSatisfy { fonts.width($0.runs, size: 12) <= width + 0.00001 })
        #expect(lines.first?.runs.map(\.text).joined() == "a re-")
    }

    @Test
    func manualSoftHyphensAreInvisibleUntilUsedAndRemainSearchable() throws {
        let fonts = try FontCatalog()
        let breaker = LineBreaker(fonts: fonts)
        let runs: [StyledRun] = [.init(text: "hy\u{AD}phenation", style: .regular)]
        let wide = try breaker.detailed(runs, size: 12, width: 300)
        #expect(wide.map { $0.runs.map(\.text).joined() } == ["hyphenation"])
        let width = fonts[.regular].pdf.width(of: "hy-", size: 12) + 0.01
        let narrow = try breaker.detailed(runs, size: 12, width: width)
        #expect(narrow.first?.hyphenated == true)
        #expect(narrow.flatMap(\.runs).map(\.logicalText).joined() == "hyphenation")
        #expect(narrow.flatMap(\.runs).allSatisfy { !$0.text.contains("\u{AD}") })
    }

    @Test
    func dictionaryHyphenationAvoidsCodeUrlsAndAcronyms() throws {
        let fonts = try FontCatalog(), engine = try NativePDFHyphenator.bundled()
        for (text, style) in [("hyphenation", FontStyle.code), ("HYPHENATION", .regular), ("https://hyphenation.example/path", .regular), ("9hyphenation", .regular)] {
            let lines = try LineBreaker(fonts: fonts).detailed([.init(text: text, style: style)], size: 12, width: 45, hyphenator: engine)
            #expect(lines.allSatisfy { !$0.hyphenated })
            #expect(lines.flatMap(\.runs).map(\.text).joined() == text)
        }
    }

    @Test
    func justificationUsesMeasuredSpacesAndLeavesFinalAndHardBreakLinesRagged() throws {
        let fonts = try FontCatalog()
        var style = NativePDFStyle(); style.paragraphAlignment = .justified
        let runs = [StyledRun(text: "one two three", style: .regular)]
        let natural = fonts.width(runs, size: 12)
        let line = PreparedLine(runs: runs, endsParagraph: false)
        let result = ParagraphGeometry.resolve(line, width: natural + 4, size: 12, fonts: fonts, style: style)
        #expect(abs(result.wordSpacing - 2) < 0.00001)
        #expect(result.width == natural + 4)
        #expect(abs(fonts.width(result.runs, size: 12) + result.runs.reduce(0) { $0 + $1.extraWidth(result.wordSpacing) } - result.width) < 0.00001)
        #expect(ParagraphGeometry.resolve(.init(runs: runs), width: natural + 4, size: 12, fonts: fonts, style: style).wordSpacing == 0)
        let broken = try LineBreaker(fonts: fonts).detailed([.init(text: "one two\nthree four", style: .regular)], size: 12, width: 300)
        #expect(broken.allSatisfy { $0.endsParagraph })
    }

    @Test
    func spaceExpansionIsBoundedAndNeverStretchesNonbreakingOrCodeSpaces() throws {
        let fonts = try FontCatalog()
        var style = NativePDFStyle(); style.paragraphAlignment = .justified; style.maximumWordSpaceExpansion = 0.1
        let largeGap = ParagraphGeometry.resolve(.init(runs: [.init(text: "one two", style: .regular)], endsParagraph: false), width: 300, size: 12, fonts: fonts, style: style)
        #expect(largeGap.limited && largeGap.wordSpacing == 0)
        for run in [StyledRun(text: "one two", style: .code), .init(text: "one\u{A0}two\u{202F}three", style: .regular)] {
            let result = ParagraphGeometry.resolve(.init(runs: [run], endsParagraph: false), width: 300, size: 12, fonts: fonts, style: style)
            #expect(result.wordSpacing == 0 && result.runs == [run])
        }
    }

    @Test
    func documentLanguageAndXADParagraphStyleResolveExplicitly() throws {
        let layout = try render("""
        = Typography
        :lang: en-US
        :style: {line:{align:"justify",hyphenate:true}}

        Representation and hyphenation improve the distribution of paragraph text in narrow columns. A typographical demonstration uses several sentences with internationalization and communication.
        """, geometry: .init(width: 300, height: 500, left: 30, right: 30, top: 50, bottom: 40))
        let body = layout.lines.filter { $0.kind == .paragraph }
        #expect(body.contains { $0.wordSpacing > 0 })
        #expect(body.contains { $0.hyphenated })
        #expect(body.last?.wordSpacing == 0)
        #expect(layout.lines.filter { $0.kind == .title }.allSatisfy { $0.wordSpacing == 0 && !$0.hyphenated })
    }

    @Test
    func suppliedLanguagesMustMatchAndUnknownBundledLanguagesFailClearly() throws {
        var style = NativePDFStyle(); style.hyphenate = true; style.hyphenationLanguage = "sv"
        #expect(throws: NativePDFError.self) { try render("Text.", style: style) }
        let swedish = try NativePDFHyphenator(language: "sv", patterns: "", exceptions: ["av-stav-ning"], rightMinimum: 2)
        _ = try render("avstavning", style: style, hyphenator: swedish)
        style.hyphenationLanguage = "en-US"
        #expect(throws: NativePDFError.self) { try render("Text.", style: style, hyphenator: swedish) }
        // Unsupported document languages are fine while automatic hyphenation is off.
        _ = try render("= Title\n:lang: unknown\n\nText.")
    }

    @Test
    func paragraphFlowAcrossColumnsRetainsMarkersNotesAndFinalLinePolicy() throws {
        var style = NativePDFStyle(); style.paragraphAlignment = .justified; style.hyphenate = true
        let text = String(repeating: "Representation and communication preserve original words across column boundaries. ", count: 35)
        let layout = try render("* \(text)footnote:[A note stays with its reference.]", style: style,
            geometry: .init(width: 460, height: 320, left: 30, right: 30, top: 40, bottom: 40, columns: 2))
        let body = layout.lines.filter { $0.kind == .paragraph }
        #expect(layout.pageCount > 1)
        #expect(body.filter { $0.marker != nil }.count == 1)
        #expect(body.last?.wordSpacing == 0)
        #expect(body.contains { $0.column == 1 && $0.wordSpacing > 0 })
        #expect(layout.footnotes.count == 1)
        #expect(body.allSatisfy { $0.width <= $0.availableWidth + 0.00001 })
        for link in layout.links where link.target.kind == .footnote {
            let note = try #require(layout.noteDestinations.first { $0.id == link.target.value })
            #expect(note.page == link.page && note.column == link.column)
        }
    }

    @Test(arguments: ["{line:{align:\"center\"}}", "{line:{hyphenate:1}}"])
    func invalidXADTypographyFails(_ value: String) {
        #expect(throws: NativePDFError.self) { try render("= Invalid\n:style: \(value)\n\nText.") }
    }
}
