// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore
import AsciiDocNativePDF

/// The regression harness uses only the renderer's public document API.
enum NativePDFTestFixtures {
    static func export(outputDirectory: URL) throws -> [TextEvidence] {
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        var report: [String: Any] = ["swiftPDFRevision": "64ef00b04f4adb301859c31e5211ad62f4effc09",
            "fontRevision": "ffebf8c1ee449e544955a7e813c54f9b73848eac"]
        let decoration = NativePDFDecoration(header: "ASCIIDOC / NATIVE PDF REGRESSION",
            footer: "SEMANTIC FLOW / EMBEDDED NOTO FONTS", pageNumbers: true, columnRules: true)
        func specimen(_ name: String, output: String, key: String, columns: Int = 2, gap: Double = 24, notes: NativePDFNotePlacement = .footnotes, sink: NativePDFNoteSink? = nil, running: Bool = false, book: NativePDFBookLayout? = nil, numbering: NativePDFPageNumbering? = nil) throws {
            let url = try resource(name, extension: "adoc")
            let document = AdocParser().parse(text: try String(contentsOf: url, encoding: .utf8),
                preprocessorOptions: .init(sourceURL: url), xadOptions: .init(enabled: true))
            let furniture = NativePDFDecoration(running: .init(header: "{section}", footer: "{page} / {last-page}",
                versoHeader: "{document}", suppressFirstPage: true))
            let bookFurniture = NativePDFDecoration(running: .init(header: "{section}", footer: "{page}",
                versoHeader: "{document}", suppressFirstPage: true))
            let specimenDecoration = ["equation-specimen", "matrix-specimen"].contains(name) ? NativePDFDecoration(
                header: "ASCIIDOC / NATIVE PDF", footer: "MEASURED EQUATIONS / EMBEDDED STIX FONTS", pageNumbers: true) : decoration
            let result = try NativePDFRenderer(options: .init(columns: columns, columnGap: gap,
                decoration: book != nil ? bookFurniture : running ? furniture : specimenDecoration, notePlacement: notes, noteSink: sink,
                pageNumbering: numbering ?? (running ? .init(style: .lowerRoman, start: 5) : nil), bookLayout: book))
                .render(document, sourceURL: url)
            try result.data.write(to: outputDirectory.appendingPathComponent(output))
            report[key] = try JSONSerialization.jsonObject(with: result.layoutJSON)
        }
        try specimen("specimen", output: "native-specimen.pdf", key: "layout", columns: 1)
        try specimen("column-specimen", output: "native-columns.pdf", key: "columnLayout", gap: 18)
        try specimen("list-specimen", output: "native-lists.pdf", key: "listLayout")
        try specimen("verbatim-specimen", output: "native-verbatim.pdf", key: "verbatimLayout")
        try specimen("image-specimen", output: "native-images.pdf", key: "imageLayout")
        try specimen("table-specimen", output: "native-tables.pdf", key: "tableLayout")
        try specimen("styled-specimen", output: "native-styled.pdf", key: "styledLayout", columns: 1)
        try specimen("navigation-specimen", output: "native-navigation.pdf", key: "navigationLayout")
        try specimen("generated-specimen", output: "native-generated.pdf", key: "generatedLayout", columns: 1)
        try specimen("footnote-specimen", output: "native-footnotes.pdf", key: "footnoteLayout")
        try specimen("footnote-specimen", output: "native-footnotes-single.pdf", key: "singleFootnoteLayout", columns: 1)
        try specimen("note-continuation-specimen", output: "native-note-continuation.pdf", key: "noteContinuationLayout")
        try specimen("endnote-specimen", output: "native-document-endnotes.pdf", key: "documentEndnoteLayout", notes: .documentEndnotes)
        try specimen("endnote-specimen", output: "native-section-endnotes.pdf", key: "sectionEndnoteLayout", notes: .sectionEndnotes)
        try specimen("note-counter-specimen", output: "native-note-counters.pdf", key: "noteCounterLayout", columns: 1,
            sink: NativePDFNoteSink(expression: "sink(kind:\"footnote\",scope:\"page\")"))
        try specimen("note-sink-specimen", output: "native-note-sinks.pdf", key: "noteSinkLayout",
            sink: NativePDFNoteSink(expression: "sink(kind:\"endnote\",scope:\"chapter\")"))
        try specimen("page-footnote-specimen", output: "native-page-footnotes.pdf", key: "pageFootnoteLayout",
            sink: NativePDFNoteSink(expression: "sink(kind:\"footnote\",scope:\"page\")"))
        try specimen("running-specimen", output: "native-running.pdf", key: "runningLayout", columns: 1,
            sink: NativePDFNoteSink(expression: "sink(kind:\"footnote\",scope:\"page\")"), running: true)
        try specimen("book-specimen", output: "native-book.pdf", key: "bookLayout", columns: 1,
            sink: NativePDFNoteSink(expression: "sink(kind:\"footnote\",scope:\"page\")"),
            book: .init(bodyStartID: "body", chapterStarts: .recto))
        try specimen("page-label-specimen", output: "native-page-labels.pdf", key: "pageLabelLayout", columns: 1)
        try specimen("page-label-specimen", output: "native-page-label-prefix.pdf", key: "pageLabelPrefixLayout", columns: 1,
            numbering: .init(start: 4, format: "Å-{n}"))
        try specimen("paragraph-specimen", output: "native-paragraphs.pdf", key: "paragraphLayout", gap: 18,
            sink: NativePDFNoteSink(expression: "sink(kind:\"footnote\",scope:\"page\")"))
        try specimen("caption-specimen", output: "native-captions.pdf", key: "captionLayout", gap: 18,
            sink: NativePDFNoteSink(expression: "sink(kind:\"footnote\",scope:\"page\")"))
        try specimen("equation-specimen", output: "native-equations.pdf", key: "equationLayout", columns: 1)
        try specimen("matrix-specimen", output: "native-matrices.pdf", key: "matrixLayout", columns: 1)
        try specimen("bibliography-specimen", output: "native-bibliography.pdf", key: "bibliographyLayout", columns: 1)
        try specimen("bibliography-specimen", output: "native-bibliography-columns.pdf", key: "bibliographyColumnLayout", gap: 18)
        let fonts = try ProbeFontCatalog()
        let probes = ["AVATAR To WA", "office affinity efficient", "a\u{0301} a\u{0323}\u{0301}", "Ångström café déjà vu"]
            .map { fonts[.regular].evidence($0, size: 25, style: .regular) }
        try renderProbes(probes, fonts: ProbeFontCatalog()).write(to: outputDirectory.appendingPathComponent("typography-probes.pdf"))
        report["probes"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(probes))
        report["limitations"] = ["Experimental document renderer; unsupported blocks fail explicitly.",
            "No complete layout DSL, balancing, per-side body dimensions, spanning/nested table cells, split rows, part-scoped sinks, bidi, tagged structure, or font fallback."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            .write(to: outputDirectory.appendingPathComponent("metrics.json"))
        return probes
    }

    static func resource(_ name: String, extension suffix: String) throws -> URL {
        guard let url = Bundle.module.url(forResource: name, withExtension: suffix, subdirectory: "Resources") else {
            throw NativePDFError.missingResource(name)
        }
        return url
    }
}
