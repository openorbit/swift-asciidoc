// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore
import AsciiDocBibliography

public struct NativePDFDecoration: Sendable {
    public var header: String?
    public var footer: String?
    public var pageNumbers: Bool
    public var running: NativePDFRunningContent?
    public var columnRules: Bool
    public init(header: String? = nil, footer: String? = nil, pageNumbers: Bool = false, columnRules: Bool = false, running: NativePDFRunningContent? = nil) {
        self.header = header; self.footer = footer; self.pageNumbers = pageNumbers; self.columnRules = columnRules; self.running = running
    }
}

public struct NativePDFMetadata: Sendable {
    public var title: String?
    public var author: String?
    public var subject: String?
    public init(title: String? = nil, author: String? = nil, subject: String? = nil) {
        self.title = title; self.author = author; self.subject = subject
    }
}

public struct NativePDFOptions: Sendable {
    public var style: NativePDFStyle
    public var fonts: NativePDFFontSet?
    /// A complete explicit geometry overrides page.masters. Otherwise that XAD
    /// object supplies the page, with columns/gap taken from these options.
    public var pageGeometry: NativePDFPageGeometry?
    public var columns: Int
    public var columnGap: Double
    public var decoration: NativePDFDecoration
    public var metadata: NativePDFMetadata
    public var maximumPageNotePasses: Int
    public var maximumLayoutPasses: Int
    /// A literal XAD sink overrides the native placement option.
    public var noteSink: NativePDFNoteSink?
    public var notePlacement: NativePDFNotePlacement
    /// Printed labels in running text and contents; defaults to counters.page
    /// or decimal numbering from one. Does not alter physical navigation indices.
    public var pageNumbering: NativePDFPageNumbering?
    public var bookLayout: NativePDFBookLayout?
    public var hyphenator: NativePDFHyphenator?
    public var sectionBookmarks: Bool
    public init(style: NativePDFStyle = .init(), fonts: NativePDFFontSet? = nil,
                pageGeometry: NativePDFPageGeometry? = nil, columns: Int = 1, columnGap: Double = 24,
                decoration: NativePDFDecoration = .init(), metadata: NativePDFMetadata = .init(), sectionBookmarks: Bool = true,
                notePlacement: NativePDFNotePlacement = .footnotes, noteSink: NativePDFNoteSink? = nil,
                maximumLayoutPasses: Int = 8, maximumPageNotePasses: Int = 128,
                pageNumbering: NativePDFPageNumbering? = nil, bookLayout: NativePDFBookLayout? = nil, hyphenator: NativePDFHyphenator? = nil) {
        self.style = style; self.fonts = fonts; self.pageGeometry = pageGeometry
        self.columns = columns; self.columnGap = columnGap; self.decoration = decoration; self.metadata = metadata
        self.sectionBookmarks = sectionBookmarks; self.notePlacement = notePlacement; self.noteSink = noteSink
        self.maximumLayoutPasses = maximumLayoutPasses; self.maximumPageNotePasses = maximumPageNotePasses
        self.pageNumbering = pageNumbering; self.bookLayout = bookLayout; self.hyphenator = hyphenator
    }
}

public struct NativePDFResult: Sendable {
    public let data: Data
    public let pageCount: Int
    public let style: NativePDFStyle
    public let warnings: [String]
    /// Debugging evidence for positions, source mapping, and resource reuse.
    /// This JSON schema is experimental; it is not the document API.
    public let layoutJSON: Data
}

/// Renders one already-parsed semantic document. Parsing, source IO, template
/// ingestion, and writing the result belong to the caller. Each invocation owns
/// its font subsets and assets, so a reusable renderer retains no per-run state.
public struct NativePDFRenderer: Sendable {
    public var options: NativePDFOptions
    public init(options: NativePDFOptions = .init()) { self.options = options }

    public func render(_ input: AdocDocument, sourceURL: URL? = nil) throws -> NativePDFResult {
        let document = try BibliographyProcessor.prepare(input, sourceURL: sourceURL)
        guard (1...1024).contains(options.maximumPageNotePasses) else { throw NativePDFError.invalidStyle("Page note passes must be between 1 and 1024.") }
        let files = try options.fonts ?? NativePDFFontSet.bundled()
        let style = try NativePDFStyle.resolve(document, base: options.style, fonts: files)
        let hyphenator = try style.hyphenate ? (options.hyphenator ?? NativePDFHyphenator.bundled(language: style.hyphenationLanguage)) : nil
        if let hyphenator, hyphenator.language != NativePDFHyphenator.normalized(style.hyphenationLanguage) {
            throw NativePDFError.invalidStyle("The supplied hyphenator does not match the document language.")
        }
        let geometry = try options.pageGeometry ?? PageGeometry.resolve(document, columns: options.columns, columnGap: options.columnGap)
        let placement = try options.noteSink?.placement(geometry: geometry) ?? options.notePlacement
        let fonts = try FontCatalog(fonts: files)
        let counters = try CounterConfiguration.resolve(document)
        let numbering = try options.pageNumbering ?? NativePDFPageNumbering.resolve(counters)
        let semantic = try SemanticFlow.blocks(from: document, style: style, counters: counters)
        if placement == .documentEndnotes, !semantic.flatMap(\.footnotes).isEmpty,
           let name = counters.mapping["footnote"], counters.policies[name]?.withinSection == true {
            throw NativePDFError.unsupported("Section-scoped note counters require footnotes or section endnotes; document endnotes need document-wide numbering.")
        }
        try fonts.validateEquations(semantic, style: style)
        let collected = try EndnoteFlow.collect(semantic, placement: placement)
        let book = try options.bookLayout.map { try BookLayoutPlan($0, blocks: collected) }
        let blocks = book?.prepare(collected) ?? collected
        let images: ImageCatalog?
        if blocks.contains(where: { $0.kind == .image }) {
            guard let sourceURL else { throw NativePDFError.unsupported("Local block images require the source document URL.") }
            images = try ImageCatalog(document: document, sourceURL: sourceURL)
        } else { images = nil }
        var layout = try GeneratedContent.layout(blocks, fonts: fonts, images: images, style: style, geometry: geometry,
            counters: counters, maximumPasses: options.maximumLayoutPasses, notePlacement: placement, pageFootnotes: options.noteSink?.kind == "footnote", maximumPageNotePasses: options.maximumPageNotePasses, numbering: numbering, book: book, hyphenator: hyphenator)
        try PageFurniture.apply(to: &layout, blocks: semantic, document: document, geometry: geometry,
            numbering: numbering, decoration: options.decoration, fonts: fonts, style: style)
        layout.noteSink = options.noteSink
        if !options.sectionBookmarks { layout.bookmarks = [] }
        var metadata = options.metadata
        if metadata.title == nil { metadata.title = document.header?.title?.inlines.nativeLabelText }
        BibliographyGeometry.record(in: &layout, blocks: semantic)
        EquationGeometry.record(in: &layout, fonts: fonts)
        let data = try PDFPainter.render(layout, fonts: fonts, images: images, style: style,
            decoration: options.decoration, metadata: metadata)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try .init(data: data, pageCount: layout.pageCount, style: style, warnings: layout.generation?.warnings ?? [], layoutJSON: encoder.encode(layout))
    }
}
