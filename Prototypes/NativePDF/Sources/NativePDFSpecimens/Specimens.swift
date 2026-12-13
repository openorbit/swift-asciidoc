// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore
import AsciiDocNativePDF

public struct PrototypeResult {
    public let pages: Int
    public let columnSpecimenPages: Int
    public let listSpecimenPages: Int
    public let verbatimSpecimenPages: Int
    public let imageSpecimenPages: Int
    public let tableSpecimenPages: Int
    public let styledSpecimenPages: Int
    public let navigationSpecimenPages: Int
    public let footnoteSpecimenPages: Int
    public let singleColumnFootnoteSpecimenPages: Int
    public let noteContinuationSpecimenPages: Int
    public let documentEndnoteSpecimenPages: Int
    public let sectionEndnoteSpecimenPages: Int
    public let counterNoteSpecimenPages: Int
    public let sinkNoteSpecimenPages: Int
    public let pageFootnoteSpecimenPages: Int
    public let captionSpecimenPages: Int
    public let paragraphSpecimenPages: Int
    public let pageLabelSpecimenPages: Int
    public let bookSpecimenPages: Int
    public let runningSpecimenPages: Int
    public let generatedSpecimenPages: Int
    public let outputDirectory: URL
    public let widthMismatches: Int
    public let multiScalarClusters: Int
}

/// The regression harness uses only the renderer's public document API.
public enum NativePDFSpike {
    public static func run(outputDirectory: URL, input: URL? = nil, columns: Int = 1, columnGap: Double = 24) throws -> PrototypeResult {
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        var report: [String: Any] = ["swiftPDFRevision": "64ef00b04f4adb301859c31e5211ad62f4effc09",
            "fontRevision": "ffebf8c1ee449e544955a7e813c54f9b73848eac"]
        let decoration = NativePDFDecoration(header: "ASCIIDOC / NATIVE PDF PROTOTYPE",
            footer: "SEMANTIC FLOW / EMBEDDED NOTO FONTS", pageNumbers: true, columnRules: true)
        func specimen(_ name: String, output: String, key: String, columns: Int = 2, gap: Double = 24, url: URL? = nil, notes: NativePDFNotePlacement = .footnotes, sink: NativePDFNoteSink? = nil, running: Bool = false, book: NativePDFBookLayout? = nil, numbering: NativePDFPageNumbering? = nil) throws -> Int {
            let url = try url ?? resource(name, extension: "adoc")
            let document = AdocParser().parse(text: try String(contentsOf: url, encoding: .utf8),
                preprocessorOptions: .init(sourceURL: url), xadOptions: .init(enabled: true))
            let furniture = NativePDFDecoration(running: .init(header: "{section}", footer: "{page} / {last-page}",
                versoHeader: "{document}", suppressFirstPage: true))
            let bookFurniture = NativePDFDecoration(running: .init(header: "{section}", footer: "{page}",
                versoHeader: "{document}", suppressFirstPage: true))
            let result = try NativePDFRenderer(options: .init(columns: columns, columnGap: gap,
                decoration: book != nil ? bookFurniture : running ? furniture : decoration, notePlacement: notes, noteSink: sink,
                pageNumbering: numbering ?? (running ? .init(style: .lowerRoman, start: 5) : nil), bookLayout: book))
                .render(document, sourceURL: url)
            try result.data.write(to: outputDirectory.appendingPathComponent(output))
            report[key] = try JSONSerialization.jsonObject(with: result.layoutJSON)
            return result.pageCount
        }
        let pages = try specimen("specimen", output: "native-specimen.pdf", key: "layout", columns: columns, gap: columnGap, url: input)
        let columnPages = try specimen("column-specimen", output: "native-columns.pdf", key: "columnLayout", gap: 18)
        let listPages = try specimen("list-specimen", output: "native-lists.pdf", key: "listLayout")
        let verbatimPages = try specimen("verbatim-specimen", output: "native-verbatim.pdf", key: "verbatimLayout")
        let imagePages = try specimen("image-specimen", output: "native-images.pdf", key: "imageLayout")
        let tablePages = try specimen("table-specimen", output: "native-tables.pdf", key: "tableLayout")
        let styledPages = try specimen("styled-specimen", output: "native-styled.pdf", key: "styledLayout", columns: 1)
        let navigationPages = try specimen("navigation-specimen", output: "native-navigation.pdf", key: "navigationLayout")
        let generatedPages = try specimen("generated-specimen", output: "native-generated.pdf", key: "generatedLayout", columns: 1)
        let footnotePages = try specimen("footnote-specimen", output: "native-footnotes.pdf", key: "footnoteLayout")
        let singleFootnotePages = try specimen("footnote-specimen", output: "native-footnotes-single.pdf", key: "singleFootnoteLayout", columns: 1)
        let continuationPages = try specimen("note-continuation-specimen", output: "native-note-continuation.pdf", key: "noteContinuationLayout")
        let documentEndnotePages = try specimen("endnote-specimen", output: "native-document-endnotes.pdf", key: "documentEndnoteLayout", notes: .documentEndnotes)
        let sectionEndnotePages = try specimen("endnote-specimen", output: "native-section-endnotes.pdf", key: "sectionEndnoteLayout", notes: .sectionEndnotes)
        let counterNotePages = try specimen("note-counter-specimen", output: "native-note-counters.pdf", key: "noteCounterLayout", columns: 1,
            sink: NativePDFNoteSink(expression: "sink(kind:\"footnote\",scope:\"page\")"))
        let sinkNotePages = try specimen("note-sink-specimen", output: "native-note-sinks.pdf", key: "noteSinkLayout",
            sink: NativePDFNoteSink(expression: "sink(kind:\"endnote\",scope:\"chapter\")"))
        let pageNotePages = try specimen("page-footnote-specimen", output: "native-page-footnotes.pdf", key: "pageFootnoteLayout",
            sink: NativePDFNoteSink(expression: "sink(kind:\"footnote\",scope:\"page\")"))
        let runningPages = try specimen("running-specimen", output: "native-running.pdf", key: "runningLayout", columns: 1,
            sink: NativePDFNoteSink(expression: "sink(kind:\"footnote\",scope:\"page\")"), running: true)
        let bookPages = try specimen("book-specimen", output: "native-book.pdf", key: "bookLayout", columns: 1,
            sink: NativePDFNoteSink(expression: "sink(kind:\"footnote\",scope:\"page\")"),
            book: .init(bodyStartID: "body", chapterStarts: .recto))
        let labelPages = try specimen("page-label-specimen", output: "native-page-labels.pdf", key: "pageLabelLayout", columns: 1)
        _ = try specimen("page-label-specimen", output: "native-page-label-prefix.pdf", key: "pageLabelPrefixLayout", columns: 1,
            numbering: .init(start: 4, format: "Å-{n}"))
        let paragraphPages = try specimen("paragraph-specimen", output: "native-paragraphs.pdf", key: "paragraphLayout", gap: 18,
            sink: NativePDFNoteSink(expression: "sink(kind:\"footnote\",scope:\"page\")"))
        let captionPages = try specimen("caption-specimen", output: "native-captions.pdf", key: "captionLayout", gap: 18,
            sink: NativePDFNoteSink(expression: "sink(kind:\"footnote\",scope:\"page\")"))
        let fonts = try ProbeFontCatalog()
        let probes = ["AVATAR To WA", "office affinity efficient", "a\u{0301} a\u{0323}\u{0301}", "Ångström café déjà vu"]
            .map { fonts[.regular].evidence($0, size: 25, style: .regular) }
        try renderProbes(probes, fonts: ProbeFontCatalog()).write(to: outputDirectory.appendingPathComponent("typography-probes.pdf"))
        report["probes"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(probes))
        report["limitations"] = ["Experimental document renderer; unsupported blocks fail explicitly.",
            "No complete layout DSL, balancing, per-side body dimensions, spanning/nested table cells, split rows, part-scoped sinks, bidi, tagged structure, or font fallback."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            .write(to: outputDirectory.appendingPathComponent("metrics.json"))
        return .init(pages: pages, columnSpecimenPages: columnPages, listSpecimenPages: listPages,
            verbatimSpecimenPages: verbatimPages, imageSpecimenPages: imagePages, tableSpecimenPages: tablePages,
            styledSpecimenPages: styledPages, navigationSpecimenPages: navigationPages, footnoteSpecimenPages: footnotePages, singleColumnFootnoteSpecimenPages: singleFootnotePages, noteContinuationSpecimenPages: continuationPages, documentEndnoteSpecimenPages: documentEndnotePages, sectionEndnoteSpecimenPages: sectionEndnotePages, counterNoteSpecimenPages: counterNotePages, sinkNoteSpecimenPages: sinkNotePages, pageFootnoteSpecimenPages: pageNotePages, captionSpecimenPages: captionPages, paragraphSpecimenPages: paragraphPages, pageLabelSpecimenPages: labelPages, bookSpecimenPages: bookPages, runningSpecimenPages: runningPages, generatedSpecimenPages: generatedPages, outputDirectory: outputDirectory,
            widthMismatches: probes.filter { abs($0.widthDiscrepancy) > 0.02 }.count,
            multiScalarClusters: probes.flatMap(\.glyphs).filter { $0.clusterText.unicodeScalars.count > 1 }.count)
    }

    static func resource(_ name: String, extension suffix: String) throws -> URL {
        guard let url = Bundle.module.url(forResource: name, withExtension: suffix, subdirectory: "Resources") else {
            throw NativePDFError.missingResource(name)
        }
        return url
    }
}
