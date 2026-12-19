// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import ArgumentParser
import Foundation
import AsciiDocCore
import AsciiDocNativePDF

struct NativePDFArguments: ParsableArguments {
    @Option(help: "Native PDF: number of body columns (1...8).")
    var columns: Int?

    @Option(help: "Native PDF: gap between columns in points (default: 24).")
    var columnGap: Double?

    @Option(help: "Native PDF: footnotes, document-endnotes, or section-endnotes.")
    var notes: String?

    @Option(help: "Native PDF: a literal XAD note-sink declaration. Mutually exclusive with --notes.")
    var noteSink: String?

    @Option(help: "Native PDF: ID of the first body section after front matter.")
    var bodyStart: String?

    @Option(help: "Native PDF: chapter starts: flow, page, or recto. Requires --body-start.")
    var chapterStarts: String?

    var hasOptions: Bool {
        columns != nil || columnGap != nil || notes != nil || noteSink != nil || bodyStart != nil || chapterStarts != nil
    }

    func options() throws -> NativePDFOptions {
        guard columns.map({ (1...8).contains($0) }) ?? true else {
            throw ValidationError("--columns must be between 1 and 8.")
        }
        guard columnGap.map({ $0.isFinite && $0 >= 0 }) ?? true else {
            throw ValidationError("--column-gap must be finite and nonnegative.")
        }
        guard notes == nil || noteSink == nil else {
            throw ValidationError("--notes and --note-sink are mutually exclusive.")
        }
        let placement: NativePDFNotePlacement
        if let notes {
            guard let value = NativePDFNotePlacement(rawValue: notes) else {
                throw ValidationError("--notes must be footnotes, document-endnotes, or section-endnotes.")
            }
            placement = value
        } else {
            placement = .footnotes
        }
        let chapterStart: NativePDFBookLayout.ChapterStart
        if let chapterStarts {
            guard bodyStart != nil, let value = NativePDFBookLayout.ChapterStart(rawValue: chapterStarts) else {
                throw ValidationError("--chapter-starts must be flow, page, or recto and requires --body-start.")
            }
            chapterStart = value
        } else {
            chapterStart = .page
        }
        guard bodyStart.map({ !$0.isEmpty }) ?? true else {
            throw ValidationError("--body-start must be a nonempty section ID.")
        }
        return .init(columns: columns ?? 1, columnGap: columnGap ?? 24,
            notePlacement: placement, noteSink: try noteSink.map { try NativePDFNoteSink(expression: $0) },
            bookLayout: bodyStart.map { NativePDFBookLayout(bodyStartID: $0, chapterStarts: chapterStart) })
    }
}

func renderNativePDF(
    stdin: Bool,
    inputPath: String?,
    outputPath: String?,
    attributeAssignments: [String],
    enabledExtensions: [String],
    xadOptions: XADOptions,
    options: NativePDFOptions
) throws {
    let input = stdin ? nil : inputPath.map { URL(fileURLWithPath: $0) }
    let destination: URL
    if let outputPath {
        destination = URL(fileURLWithPath: outputPath)
    } else if let input {
        destination = input.deletingPathExtension().appendingPathExtension("pdf")
    } else {
        throw ValidationError("Provide --output when converting stdin to PDF.")
    }
    guard input?.standardizedFileURL.resolvingSymlinksInPath() != destination.standardizedFileURL.resolvingSymlinksInPath() else {
        throw ValidationError("Input and output must differ.")
    }
    let parsed = try parseRenderDocument(stdin: stdin, inputPath: inputPath,
        attributeAssignments: attributeAssignments, enabledExtensions: enabledExtensions, xadOptions: xadOptions)
    let result = try NativePDFRenderer(options: options).render(parsed.document, sourceURL: input)
    for warning in result.warnings {
        FileHandle.standardError.write(Data("Native PDF warning: \(warning)\n".utf8))
    }
    try result.data.write(to: destination, options: .atomic)
    FileHandle.standardError.write(Data("Wrote \(destination.path) (\(result.pageCount) pages)\n".utf8))
}
